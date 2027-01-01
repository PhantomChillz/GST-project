import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ocr.dart';
import 'invoice_tax.dart';
import 'receipt_tax.dart';
import 'invoice_tax_page.dart';

class ReceiptTaxPage extends StatefulWidget {
  const ReceiptTaxPage({super.key, this.receiptText});

  final String? receiptText;

  @override
  State<ReceiptTaxPage> createState() => _ReceiptTaxPageState();
}

class _ReceiptTaxPageState extends State<ReceiptTaxPage> {
  final _picker = ImagePicker();
  final _date = TextEditingController();
  final _taxable = TextEditingController();
  final _cgst = TextEditingController();
  final _stateGst = TextEditingController();
  final _cgstRate = TextEditingController();
  final _stateGstRate = TextEditingController();
  final _totalGst = TextEditingController();
  final _scroll = ScrollController();
  RestaurantBillAssessment? _result;
  String? _summaryIssue;
  List<InvoiceLine> _items = [];
  String? _notice;
  String? _readText;
  bool _usesUtgst = false;
  int? _igstPaise;
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    final text = widget.receiptText;
    if (text != null) {
      _readText = text;
      _fill(readInvoice(text));
    }
  }

  @override
  void dispose() {
    for (final field in [
      _date,
      _taxable,
      _cgst,
      _stateGst,
      _cgstRate,
      _stateGstRate,
      _totalGst,
    ]) {
      field.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _fill(InvoiceDraft invoice) {
    final draft = invoice.summary;
    final date = draft.date;
    _date.text = date == null ? '' : date.toIso8601String().split('T').first;
    _taxable.text = _amountText(draft.taxablePaise);
    _cgst.text = _amountText(draft.cgstPaise);
    _stateGst.text = _amountText(draft.stateGstPaise);
    _cgstRate.text = draft.cgstRate ?? '';
    _stateGstRate.text = draft.stateGstRate ?? '';
    _totalGst.text = _amountText(draft.totalGstPaise);
    _usesUtgst = draft.usesUtgst;
    _igstPaise = draft.igstPaise;
    _items = invoice.itemIssue == null ? invoice.lines : [];
    _summaryIssue = draft.summaryIssue;
    _notice = null;
    _result = _evaluate();
  }

  String _amountText(int? paise) =>
      paise == null ? '' : formatPaise(paise).substring(1);

  Future<void> _import() async {
    setState(() => _reading = true);
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 3200,
      );
      if (file == null || !mounted) return;
      if (await file.length() > 24 * 1024 * 1024) {
        if (mounted) {
          setState(
            () => _notice = 'Choose a receipt image smaller than 24 MB.',
          );
        }
        return;
      }
      final text = await readPhoto(file);
      if (mounted)
        setState(() {
          _readText = text;
          _fill(readInvoice(text));
        });
    } catch (_) {
      if (mounted) {
        setState(
          () => _notice = 'Couldn’t read the receipt. Try a clear photo or enter the amounts below.',
        );
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  RestaurantBillAssessment _evaluate() => assessRestaurantBill(
    ReceiptTaxDraft(
      date: parseInvoiceDate(_date.text),
      taxablePaise: parsePaise(_taxable.text),
      cgstPaise: parsePaise(_cgst.text),
      stateGstPaise: parsePaise(_stateGst.text),
      cgstRate: _cgstRate.text.trim().isEmpty ? null : _cgstRate.text,
      stateGstRate: _stateGstRate.text.trim().isEmpty
          ? null
          : _stateGstRate.text,
      totalGstPaise: parsePaise(_totalGst.text),
      summaryIssue: _summaryIssue,
      igstPaise: _igstPaise,
      usesUtgst: _usesUtgst,
    ),
    _items,
    premises: restaurantPremisesFromReceipt(_readText ?? ''),
  );

  void _check() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _result = _evaluate());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _openSource(String url) async {
    if (!await launchUrl(
          Uri.parse(url),
          mode: LaunchMode.externalApplication,
        ) &&
        mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn’t open the official source.')),
      );
    }
  }

  Widget _field(
    TextEditingController field,
    String label, {
    String? hint,
    bool money = false,
  }) {
    return TextField(
      enabled: !_reading,
      controller: field,
      autocorrect: false,
      keyboardType: money
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.datetime,
      textInputAction: TextInputAction.next,
      onChanged: (_) {
        if (_result != null) setState(() => _result = null);
      },
      decoration: InputDecoration(
        border: const OutlineInputBorder(),
        labelText: label,
        hintText: hint,
        prefixText: money ? '₹ ' : null,
      ),
    );
  }

  Widget _verdict(BuildContext context, RestaurantBillAssessment result) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (icon, ink, surface) = switch (result.verdict) {
      TaxVerdict.matches => (
        Icons.check_circle,
        const Color(0xff09613c),
        const Color(0xffe8f4ed),
      ),
      TaxVerdict.mismatch => (
        Icons.cancel,
        colors.error,
        colors.errorContainer,
      ),
      TaxVerdict.needsReview => (
        Icons.info_outline,
        colors.onSurfaceVariant,
        colors.surfaceContainerHighest,
      ),
    };
    final gstRate = result.chargedRate;
    final expected = result.expectedRate;
    final central = parsePaise(_cgst.text);
    final state = parsePaise(_stateGst.text);
    final stateLabel = _usesUtgst ? 'UTGST' : 'SGST';
    return Semantics(
      liveRegion: true,
      child: Card(
        color: surface,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, size: 48, color: ink),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      result.title,
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (gstRate != null)
                Text(
                  expected == null
                      ? 'Charged $gstRate%'
                      : 'Charged $gstRate% · Expected $expected%',
                  style: theme.textTheme.titleMedium,
                ),
              if (result.chargedPaise case final gst?)
                Text('GST charged · ${formatPaise(gst)}'),
              const SizedBox(height: 8),
              Text(result.explanation),
              if (central != null || state != null || _igstPaise != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    if (central != null) Text('CGST ${formatPaise(central)}'),
                    if (state != null)
                      Text('$stateLabel ${formatPaise(state)}'),
                    if (_igstPaise case final igst?)
                      Text('IGST ${formatPaise(igst)}'),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('Check GST charged')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              children: [
                if (result != null) ...[
                  _verdict(context, result),
                  const SizedBox(height: 12),
                ],
                OutlinedButton.icon(
                  onPressed: _reading ? null : _import,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(
                    _readText == null
                        ? 'Read receipt photo'
                        : 'Scan another photo',
                  ),
                ),
                if (_reading) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(
                    semanticsLabel: 'Reading receipt',
                  ),
                ],
                if (_notice != null) ...[
                  const SizedBox(height: 8),
                  Text(_notice!),
                ],
                ExpansionTile(
                  title: const Text('Bill details'),
                  initiallyExpanded: _readText == null,
                  children: [
                    _field(_date, 'Invoice date', hint: 'YYYY-MM-DD'),
                    const SizedBox(height: 12),
                    _field(_taxable, 'Amount before GST', money: true),
                    const SizedBox(height: 12),
                    _field(_cgst, 'CGST charged', money: true),
                    const SizedBox(height: 12),
                    _field(
                      _stateGst,
                      _usesUtgst ? 'UTGST charged' : 'SGST or UTGST charged',
                      money: true,
                    ),
                    ExpansionTile(
                      title: const Text('Printed GST total and rates'),
                      children: [
                        _field(_totalGst, 'Total GST printed', money: true),
                        _field(_cgstRate, 'CGST rate (%)'),
                        _field(_stateGstRate, 'SGST or UTGST rate (%)'),
                      ],
                    ),
                    FilledButton(
                      onPressed: _reading ? null : _check,
                      child: const Text('Recheck corrected details'),
                    ),
                    if (_readText case final text?)
                      ExpansionTile(
                        title: const Text('Text read from the bill'),
                        children: [
                          SelectableText(text.replaceAll('\f', '\n\n')),
                        ],
                      ),
                  ],
                ),
                TextButton(
                  onPressed: () => Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                      builder: (_) => InvoiceTaxPage(receiptText: _readText),
                    ),
                  ),
                  child: const Text('Check individual items instead'),
                ),
                ExpansionTile(
                  title: const Text('Official GST rules'),
                  children: [
                    ListTile(
                      title: const Text('CBIC rate schedule · Heading 9963'),
                      trailing: const Icon(Icons.open_in_new, size: 18),
                      onTap: () => _openSource(gstRateSchedule),
                    ),
                    ListTile(
                      title: const Text(
                        'Specified premises · Notification 05/2025',
                      ),
                      trailing: const Icon(Icons.open_in_new, size: 18),
                      onTap: () => _openSource(specifiedPremisesNotification),
                    ),
                    ListTile(
                      title: const Text(
                        'Takeaway services · Circular 164/20/2021',
                      ),
                      trailing: const Icon(Icons.open_in_new, size: 18),
                      onTap: () => _openSource(restaurantServiceCircular),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

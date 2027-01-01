import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ocr.dart';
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
  RestaurantPremises _premises = RestaurantPremises.unknown;
  RestaurantTaxResult? _result;
  String? _notice;
  String? _readText;
  bool _confirmed = false;
  bool _usesUtgst = false;
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    final text = widget.receiptText;
    if (text != null) {
      _readText = text;
      _fill(readReceiptTax(text));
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

  void _fill(ReceiptTaxDraft draft) {
    final date = draft.date;
    _date.text = date == null ? '' : date.toIso8601String().split('T').first;
    _taxable.text = _amountText(draft.taxablePaise);
    _cgst.text = _amountText(draft.cgstPaise);
    _stateGst.text = _amountText(draft.stateGstPaise);
    _cgstRate.text = draft.cgstRate ?? '';
    _stateGstRate.text = draft.stateGstRate ?? '';
    _totalGst.text = _amountText(draft.totalGstPaise);
    _usesUtgst = draft.usesUtgst;
    _premises = RestaurantPremises.unknown;
    _result = null;
    final found = [
      draft.date,
      draft.taxablePaise,
      draft.cgstPaise,
      draft.stateGstPaise,
    ].where((value) => value != null).length;
    _confirmed = found == 4 && draft.summaryIssue == null;
    if (found == 4) _result = _evaluate();
    _notice =
        draft.summaryIssue ??
        (found == 0
            ? 'No date or tax amounts could be read. Expand the detected text below, or enter the amounts from your bill.'
            : 'Read $found of 4 required fields. Review the amounts below.');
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
          _fill(readReceiptTax(text));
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

  RestaurantTaxResult _evaluate() =>
      _totalGst.text.trim().isNotEmpty && parsePaise(_totalGst.text) == null
      ? const RestaurantTaxResult(
          TaxVerdict.needsReview,
          'Enter the printed GST total as an amount in rupees.',
        )
      : checkRestaurantTax(
          date: parseInvoiceDate(_date.text),
          taxablePaise: parsePaise(_taxable.text),
          cgstPaise: parsePaise(_cgst.text),
          stateGstPaise: parsePaise(_stateGst.text),
          premises: _premises,
          singleRestaurantService: _confirmed,
          cgstRate: _cgstRate.text.trim().isEmpty ? null : _cgstRate.text,
          stateGstRate: _stateGstRate.text.trim().isEmpty
              ? null
              : _stateGstRate.text,
          usesUtgst: _usesUtgst,
          printedTotalPaise: parsePaise(_totalGst.text),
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

  Widget _verdict(BuildContext context, RestaurantTaxResult result) {
    final colors = Theme.of(context).colorScheme;
    final (title, icon, background) = switch (result.verdict) {
      TaxVerdict.matches => (
        'GST amounts match',
        Icons.check_circle_outline,
        colors.primaryContainer,
      ),
      TaxVerdict.mismatch => (
        'GST mismatch',
        Icons.error_outline,
        colors.errorContainer,
      ),
      TaxVerdict.needsReview => (
        'Needs review',
        Icons.info_outline,
        colors.surfaceContainerHighest,
      ),
    };
    final component = result.expectedComponentPaise;
    final charged = result.chargedPaise;
    final stateTax = _usesUtgst ? 'UTGST' : 'SGST';
    final taxable = parsePaise(_taxable.text);
    final central = parsePaise(_cgst.text);
    final state = parsePaise(_stateGst.text);
    String detail(int amount, String rate) =>
        '${formatPaise(amount)}${rate.trim().isEmpty ? '' : ' ($rate%)'}';
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (taxable != null)
              Text('Amount before GST · ${formatPaise(taxable)}'),
            if (central != null)
              Text('CGST charged · ${detail(central, _cgstRate.text)}'),
            if (state != null)
              Text('$stateTax charged · ${detail(state, _stateGstRate.text)}'),
            if (charged != null)
              Text('Sum of tax components · ${formatPaise(charged)}'),
            const SizedBox(height: 8),
            if (component != null) ...[
              Text('Expected · ${result.expectedRate}% total'),
              Text(
                'CGST ${formatPaise(component)} + $stateTax ${formatPaise(component)}',
              ),
              const SizedBox(height: 8),
            ],
            Text(result.reason),
          ],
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
                Text(
                  'Restaurant and takeaway receipts',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Review the amounts read from your bill and check the tax rate.',
                ),
                const SizedBox(height: 12),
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
                if (result != null) ...[
                  const SizedBox(height: 16),
                  _verdict(context, result),
                ],
                if (_readText != null)
                  ExpansionTile(
                    title: const Text('Text read from the bill'),
                    children: [
                      SelectableText(
                        _readText!.trim().isEmpty
                            ? 'No text detected.'
                            : _readText!.replaceAll('\f', '\n\n'),
                      ),
                    ],
                  ),
                const SizedBox(height: 18),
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
                  subtitle: const Text('Optional'),
                  children: [
                    _field(_totalGst, 'Total GST printed', money: true),
                    const SizedBox(height: 10),
                    _field(_cgstRate, 'CGST rate (%)'),
                    const SizedBox(height: 10),
                    _field(_stateGstRate, 'SGST or UTGST rate (%)'),
                    const SizedBox(height: 10),
                  ],
                ),
                const SizedBox(height: 12),
                ExpansionTile(
                  title: const Text('Refine this check (optional)'),
                  subtitle: Text(switch (_premises) {
                    RestaurantPremises.unknown =>
                      'Both restaurant rates compared',
                    RestaurantPremises.outsideSpecified =>
                      'Standalone restaurant or café',
                    RestaurantPremises.specified =>
                      'Hotel with confirmed 18% category',
                  }),
                  children: [
                    const Text(
                      'If you ate at a standalone restaurant, select that option. Some hotel restaurants have a different GST rate. You can leave this as unsure.',
                    ),
                    for (final option in [
                      (
                        RestaurantPremises.outsideSpecified,
                        'Standalone restaurant or café',
                      ),
                      (RestaurantPremises.unknown, 'Not sure'),
                      (
                        RestaurantPremises.specified,
                        'Hotel with confirmed 18% category',
                      ),
                    ])
                      ListTile(
                        title: Text(option.$2),
                        leading: Icon(
                          _premises == option.$1
                              ? Icons.radio_button_checked
                              : Icons.radio_button_unchecked,
                        ),
                        onTap: _reading
                            ? null
                            : () => setState(() {
                                _premises = option.$1;
                                _result = _evaluate();
                              }),
                      ),
                  ],
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text(
                    'These amounts cover only restaurant food service.',
                  ),
                  value: _confirmed,
                  onChanged: _reading
                      ? null
                      : (value) => setState(() {
                          _confirmed = value ?? false;
                          _result = null;
                        }),
                ),
                FilledButton.icon(
                  onPressed: _reading ? null : _check,
                  icon: const Icon(Icons.calculate_outlined),
                  label: const Text('Check tax'),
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

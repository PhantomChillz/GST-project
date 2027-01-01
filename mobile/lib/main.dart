import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'gstin.dart';
import 'ocr.dart';
import 'invoice_tax.dart';
import 'invoice_tax_page.dart';
import 'receipt_tax.dart';
import 'receipt_tax_page.dart';
import 'registry.dart';
import 'scan_page.dart';

const _paper = Color(0xfff6f5ee);
const _ink = Color(0xff112b24);
const _muted = Color(0xff52645a);
const _green = Color(0xff21614b);
const _keyline = Color(0xffdce3d8);
const _mint = Color(0xffcbf3d9);

void main() => runApp(const GstCheckApp());

class GstCheckApp extends StatelessWidget {
  const GstCheckApp({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: _green, surface: _paper),
      scaffoldBackgroundColor: _paper,
    );
    return MaterialApp(
      title: 'GST Check',
      debugShowCheckedModeBanner: false,
      theme: theme.copyWith(
        textTheme: theme.textTheme.apply(bodyColor: _ink, displayColor: _ink),
        appBarTheme: const AppBarTheme(
          backgroundColor: _paper,
          foregroundColor: _ink,
        ),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: _ink,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 20),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: _ink,
            side: const BorderSide(color: _keyline),
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
      ),
      home: const _Home(),
    );
  }
}

class _Home extends StatefulWidget {
  const _Home();

  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  String? _gstin;
  String? _receiptText;
  List<String> _unverified = [];
  final _lookupSection = GlobalKey();
  final _picker = ImagePicker();
  RegistryResult? _result;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _restorePicker();
  }

  Future<void> _restorePicker() async {
    try {
      final response = await _picker.retrieveLostData();
      final files = response.files;
      if (mounted && files != null && files.isNotEmpty) {
        await _readFile(files.first);
      }
    } on UnimplementedError {
      // Only Android returns a recovered image.
    } on UnsupportedError {
      // Other platforms keep the original picker request.
    } on PlatformException {
      // The new session can still open the picker.
    }
  }

  void _notify(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _focusLookup() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final section = _lookupSection.currentContext;
      if (section != null) {
        Scrollable.ensureVisible(
          section,
          duration: const Duration(milliseconds: 300),
        );
      }
    });
  }

  Future<void> _openScanner() async {
    final receipt = await Navigator.push<({String text, List<String> gstins})>(
      context,
      MaterialPageRoute(builder: (_) => const ScanPage()),
    );
    if (!mounted || receipt == null) return;
    await _acceptReceipt(receipt.text);
  }

  Future<void> _acceptReceipt(String text) async {
    setState(() {
      _receiptText = text;
      _gstin = null;
      _result = null;
      _unverified = findUnverifiedGstins(text);
    });
    final candidates = findGstins(text);
    _focusLookup();
    if (candidates.isNotEmpty) await _setCandidates(candidates);
  }

  Future<void> _openTaxCheck() async {
    final type = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'What did you buy?',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              ListTile(
                leading: const Icon(Icons.restaurant),
                title: const Text('Food at a restaurant or takeaway'),
                subtitle: const Text('Check the tax on a restaurant bill'),
                onTap: () => Navigator.pop(context, 'restaurant'),
              ),
              ListTile(
                leading: const Icon(Icons.shopping_bag_outlined),
                title: const Text('Goods or other services'),
                subtitle: const Text('Check the tax rate for each item'),
                onTap: () => Navigator.pop(context, 'items'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || type == null) return;
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => type == 'restaurant'
            ? ReceiptTaxPage(receiptText: _receiptText)
            : InvoiceTaxPage(receiptText: _receiptText),
      ),
    );
  }

  Future<void> _choosePhoto() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 3200,
      );
      if (mounted && file != null) await _readFile(file);
    } catch (_) {
      if (mounted) _notify('Couldn’t open the photo library.');
    }
  }

  Future<void> _readFile(XFile file) async {
    setState(() {
      _busy = true;
      _gstin = null;
      _receiptText = null;
      _result = null;
      _unverified = [];
    });
    try {
      if (await file.length() > 24 * 1024 * 1024) {
        if (mounted) _notify('Choose a receipt image smaller than 24 MB.');
        return;
      }
      final text = await readPhoto(file);
      if (!mounted) return;
      await _acceptReceipt(text);
    } catch (_) {
      if (mounted) {
        _notify('Couldn’t read this image. Try a clear JPEG or PNG.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setCandidates(List<String> candidates) async {
    final selected = candidates.length == 1
        ? candidates.single
        : await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            builder: (context) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                children: [
                  Text(
                    'Choose the seller’s GSTIN',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  for (final candidate in candidates)
                    ListTile(
                      title: Text(candidate),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(context, candidate),
                    ),
                ],
              ),
            ),
          );
    if (!mounted || selected == null) return;
    await _verify(selected);
  }

  Future<void> _copy(String value, String message) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (mounted) _notify(message);
    } catch (_) {
      if (mounted) {
        _notify('Clipboard unavailable. You can select and copy the text.');
      }
    }
  }

  Future<void> _reviewGstin(String candidate) async {
    final controller = TextEditingController(text: candidate);
    final form = GlobalKey<FormState>();
    final corrected = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Review detected GSTIN'),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: controller,
                  textCapitalization: TextCapitalization.characters,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'GSTIN on your bill',
                  ),
                  validator: (value) => gstinValidationMessage(value ?? ''),
                ),
                if (gstinValidationMessage(candidate) != null) ...[
                  const SizedBox(height: 10),
                  Text(gstinValidationMessage(candidate)!),
                ],
                if (suggestGstins(candidate).isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Possible OCR correction. Select only if it matches your bill.',
                  ),
                  for (final suggestion in suggestGstins(candidate))
                    TextButton(
                      onPressed: () {
                        controller.text = suggestion;
                        form.currentState?.validate();
                      },
                      child: Text(suggestion),
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, normalizeGstin(controller.text));
              }
            },
            child: const Text('Verify GSTIN'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (mounted && corrected != null) await _verify(corrected);
  }

  Future<void> _verify(String gstin) async {
    if (!isGstin(gstin)) return;
    setState(() {
      _gstin = gstin;
      _busy = true;
      _result = null;
    });
    _focusLookup();
    final result = await verifyGstin(gstin);
    if (!mounted) return;
    setState(() {
      _result = result;
      _busy = false;
    });
  }

  Widget _scanPanel() {
    return _Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _PanelHeading(
            icon: Icons.document_scanner_outlined,
            title: 'Scan a receipt',
          ),
          const SizedBox(height: 14),
          const Text(
            'Take a photo of the entire bill, or upload one from your gallery.',
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _busy ? null : _openScanner,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text('Open camera'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _choosePhoto,
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Choose a photo'),
          ),
          const SizedBox(height: 14),
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.lock_outline, size: 16, color: _muted),
              SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Only the detected GSTIN is sent for lookup.',
                  style: TextStyle(color: _muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _lookupPanel() {
    final result = _result;
    final gstin = _gstin;
    return _Surface(
      key: _lookupSection,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _PanelHeading(
            icon: Icons.fact_check_outlined,
            title: '1. Seller registration',
          ),
          const SizedBox(height: 16),
          if (gstin == null && !_busy && _unverified.isEmpty)
            Text(
              _receiptText == null
                  ? 'Scan a receipt to check its seller’s GST registration.'
                  : 'No GSTIN read. Enter the GSTIN from the bill or scan again.',
              style: TextStyle(color: _muted, height: 1.45),
            ),
          if (gstin == null && !_busy && _unverified.isNotEmpty) ...[
            const Text(
              'GSTIN needs review',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
            ),
            const SizedBox(height: 8),
            for (final candidate in _unverified) ...[
              SelectableText(
                candidate,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 18),
              ),
              Text(gstinValidationMessage(candidate) ?? ''),
              TextButton(
                onPressed: () => _reviewGstin(candidate),
                child: const Text('Correct GSTIN'),
              ),
              const SizedBox(height: 8),
            ],
            const Text(
              'Compare the detected text with the bill. Registration has not been checked.',
            ),
          ],
          if (gstin == null &&
              !_busy &&
              _receiptText != null &&
              _unverified.isEmpty)
            TextButton(
              onPressed: () => _reviewGstin(''),
              child: const Text('Enter GSTIN'),
            ),
          if (gstin != null) ...[
            const Text(
              'Detected seller GSTIN',
              style: TextStyle(color: _muted),
            ),
            const SizedBox(height: 4),
            SelectableText(
              gstin,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
          if (_busy) ...[
            if (gstin != null) const SizedBox(height: 12),
            Text(
              gstin == null ? 'Reading receipt…' : 'Checking GST registration…',
            ),
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
          ],
          if (result != null) ...[
            const SizedBox(height: 14),
            _ResultCard(result: result, onCopy: _copy),
            if (result.outcome == RegistryOutcome.unavailable &&
                gstin != null &&
                result.retryable)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => _verify(gstin),
                  child: const Text('Retry search'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _taxPanel() {
    final text = _receiptText ?? '';
    final tax = readReceiptTax(text);
    final invoice = readInvoice(text);
    final total =
        tax.totalGstPaise ??
        (tax.cgstPaise != null && tax.stateGstPaise != null
            ? tax.cgstPaise! + tax.stateGstPaise!
            : null);
    final date = tax.date;
    final found = [
      tax.date,
      tax.taxablePaise,
      tax.cgstPaise,
      tax.stateGstPaise,
    ].where((value) => value != null).length;
    return _Surface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _PanelHeading(
            icon: Icons.calculate_outlined,
            title: '2. GST charged',
          ),
          const SizedBox(height: 12),
          if (found == 0 && invoice.lines.isEmpty)
            const Text(
              'We could not read the tax amounts or item details. You can review the detected text, scan again or enter the missing amounts.',
            )
          else ...[
            if (date != null)
              Text('Bill date: ${date.toIso8601String().split('T').first}'),
            if (tax.taxablePaise != null)
              Text('Before GST: ${formatPaise(tax.taxablePaise!)}'),
            if (total != null)
              Text(
                'GST read: ${formatPaise(total)}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                ),
              ),
            if (invoice.lines.isNotEmpty)
              Text('${invoice.lines.length} item(s) read'),
            const SizedBox(height: 6),
            const Text(
              'Review these details to check whether the tax was correct.',
            ),
          ],
          if (tax.summaryIssue != null) Text(tax.summaryIssue!),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _openTaxCheck,
            icon: const Icon(Icons.calculate_outlined),
            label: const Text('Review tax on this bill'),
          ),
          ExpansionTile(
            title: const Text('Text read from the bill'),
            children: [
              SelectableText(
                text.trim().isEmpty
                    ? 'No text was detected.'
                    : text.replaceAll('\f', '\n\n'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) {
            final wide = viewport.maxWidth >= 800;
            final cards = <Widget>[
              _scanPanel(),
              const SizedBox(height: 16),
              _lookupPanel(),
              if (_receiptText != null) ...[
                const SizedBox(height: 16),
                _taxPanel(),
              ],
            ];
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                wide ? 40 : 18,
                wide ? 26 : 14,
                wide ? 40 : 18,
                28,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1000),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: _ink,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.verified_outlined,
                              color: _mint,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 11),
                          const Text(
                            'GST Check',
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: wide ? 44 : 27),
                      Text(
                        'Check your bill',
                        style: TextStyle(
                          fontSize: wide ? 54 : 40,
                          height: 1.06,
                          fontWeight: FontWeight.w800,
                          letterSpacing: wide ? -2.5 : -1.5,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Scan once to check the seller’s registration and the GST charged.',
                        style: TextStyle(
                          fontSize: 16,
                          color: _muted,
                          height: 1.45,
                        ),
                      ),
                      SizedBox(height: wide ? 32 : 23),
                      ...cards,
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Surface extends StatelessWidget {
  const _Surface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: _keyline),
        borderRadius: BorderRadius.circular(23),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsets.all(19), child: child),
    );
  }
}

class _PanelHeading extends StatelessWidget {
  const _PanelHeading({required this.icon, required this.title});
  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, color: _green),
      const SizedBox(width: 10),
      Flexible(
        child: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20),
        ),
      ),
    ],
  );
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result, required this.onCopy});
  final RegistryResult result;
  final void Function(String, String) onCopy;

  static const _labels = {
    'legalName': 'Legal name',
    'tradeName': 'Trade name',
    'taxpayerType': 'Taxpayer type',
    'registrationDate': 'Registered on',
    'cancellationDate': 'Cancelled on',
    'constitution': 'Business structure',
    'state': 'State',
    'address': 'Registered address',
    'stateJurisdiction': 'State jurisdiction',
    'centralJurisdiction': 'Central jurisdiction',
    'businessActivities': 'Business activities',
    'eInvoiceStatus': 'E-invoicing status',
  };

  @override
  Widget build(BuildContext context) {
    final (icon, title, color, background) = switch (result.outcome) {
      RegistryOutcome.active => (
        Icons.check,
        'Registration is active',
        _green,
        const Color(0xffe4f8e9),
      ),
      RegistryOutcome.inactive => (
        Icons.close,
        'Registration is not active',
        const Color(0xff922e29),
        const Color(0xfffbe8e5),
      ),
      RegistryOutcome.notFound => (
        Icons.search_off,
        'No matching registration',
        _muted,
        _paper,
      ),
      RegistryOutcome.reported => (
        Icons.info_outline,
        result.status ?? 'Status reported',
        _muted,
        _paper,
      ),
      RegistryOutcome.unavailable => (
        Icons.cloud_off_outlined,
        'Couldn’t verify right now',
        _muted,
        _paper,
      ),
    };
    final json = const JsonEncoder.withIndent('  ').convert(result.data);
    final hasDetails = result.taxpayer.isNotEmpty;
    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(15),
            ),
            padding: const EdgeInsets.all(13),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: color,
                  foregroundColor: Colors.white,
                  child: Icon(icon, size: 22),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: color,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (result.outcome == RegistryOutcome.inactive &&
                          result.status != null)
                        Text(result.status!),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (result.outcome == RegistryOutcome.notFound ||
              result.outcome == RegistryOutcome.unavailable) ...[
            const SizedBox(height: 10),
            Text(
              result.outcome == RegistryOutcome.notFound
                  ? 'Review the GSTIN on the bill and try again.'
                  : (result.message ?? 'Try the search again.'),
            ),
          ],
          if (hasDetails) ...[
            const SizedBox(height: 10),
            for (final field in _labels.entries)
              if (result.taxpayer[field.key] case final String value
                  when value.trim().isNotEmpty)
                _Detail(field.value, value),
            if (result.data['source'] case final String source)
              _Detail('Source', source),
            if (result.data['checkedAt'] case final String checkedAt)
              _Detail(
                'Checked at',
                DateTime.tryParse(checkedAt)
                        ?.toLocal()
                        .toString()
                        .split('.')
                        .first ??
                    checkedAt,
              ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('View JSON'),
              children: [
                Container(
                  width: double.infinity,
                  color: _paper,
                  padding: const EdgeInsets.all(12),
                  child: SelectableText(
                    json,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => onCopy(json, 'JSON copied.'),
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copy JSON'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: _muted, fontSize: 12)),
        SelectableText(
          value,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
}

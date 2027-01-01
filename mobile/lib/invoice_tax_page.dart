import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'invoice_tax.dart';
import 'ocr.dart';
import 'receipt_tax.dart';
import 'receipt_tax_page.dart';

class InvoiceTaxPage extends StatefulWidget {
  const InvoiceTaxPage({super.key, this.receiptText});

  final String? receiptText;

  @override
  State<InvoiceTaxPage> createState() => _InvoiceTaxPageState();
}

String _number(int? paise) =>
    paise == null ? '' : formatPaise(paise).substring(1);

class _InvoiceTaxPageState extends State<InvoiceTaxPage> {
  final _catalog = GstCatalog.load();
  final _date = TextEditingController();
  final _printed = TextEditingController();
  final _lines = <InvoiceLine>[];
  final _selections = <InvoiceLine, GstRule>{};
  InvoiceSplit _split = InvoiceSplit.unknown;
  bool _confirmed = false;
  bool _reading = false;
  String? _readText;
  ReceiptTaxDraft? _summary;
  String? _itemIssue;
  bool _totalFromComponents = false;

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
    _date.dispose();
    _printed.dispose();
    super.dispose();
  }

  void _fill(InvoiceDraft draft) {
    _date.text = draft.date?.toIso8601String().split('T').first ?? '';
    final summary = draft.summary;
    _totalFromComponents =
        draft.printedGst == null &&
        summary.cgstPaise != null &&
        summary.stateGstPaise != null;
    _printed.text = _number(
      draft.printedGst ??
          (_totalFromComponents
              ? summary.cgstPaise! + summary.stateGstPaise!
              : null),
    );
    _lines
      ..clear()
      ..addAll(draft.lines);
    _selections.clear();
    _confirmed = false;
    _summary = draft.summary;
    _itemIssue = draft.itemIssue;
    _split = draft.split;
  }

  Future<void> _import() async {
    setState(() => _reading = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 3200,
      );
      if (file == null || !mounted) return;
      if (await file.length() > 24 * 1024 * 1024) throw const FormatException();
      final text = await readPhoto(file);
      if (mounted)
        setState(() {
          _readText = text;
          _fill(readInvoice(text));
        });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Choose a readable receipt image smaller than 24 MB.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _edit(GstCatalog? catalog, [int? index]) async {
    final previous = index == null ? null : _lines[index];
    final result = await showModalBottomSheet<InvoiceLine>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _LineEditor(
        line: previous == null ? null : _classifiedLine(catalog, previous),
        catalog: catalog,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        _lines.add(result);
      } else {
        _selections.remove(previous);
        _lines[index] = result;
      }
      _confirmed = false;
    });
  }

  Future<void> _pickRule(List<GstRule> rules, InvoiceLine line) async {
    final chosen = await showModalBottomSheet<GstRule>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .7,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Select the applicable entry',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Text(
              'Read the description and conditions. Leave the line unresolved if you are unsure.',
            ),
            for (final rule in rules)
              ListTile(
                title: Text('${_number(rule.rate)}% · ${rule.id}'),
                subtitle: Text(rule.description),
                trailing: IconButton(
                  tooltip: 'Open official rule',
                  icon: const Icon(Icons.open_in_new),
                  onPressed: () => launchUrl(
                    Uri.parse(rule.source),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                onTap: () => Navigator.pop(context, rule),
              ),
          ],
        ),
      ),
    );
    if (mounted && chosen != null) setState(() => _selections[line] = chosen);
  }

  Future<void> _enterReferenceRate(InvoiceLine line) async {
    final rule = await showDialog<GstRule>(
      context: context,
      builder: (_) => _ReferenceRateDialog(split: _split),
    );
    if (mounted && rule != null) setState(() => _selections[line] = rule);
  }

  InvoiceLine _classifiedLine(GstCatalog? catalog, InvoiceLine line) {
    if (catalog == null || line.code.isNotEmpty) return line;
    final matches = catalog.classify(line);
    if (matches.length != 1 ||
        matches.single.evidence == 'Possible description match')
      return line;
    return line.withCode(matches.single.category.code);
  }

  GstRule? _automaticRule(GstCatalog? catalog, InvoiceLine line) =>
      catalog?.selectRule(
        _classifiedLine(catalog, line),
        parseInvoiceDate(_date.text.trim()),
        _split,
      );

  LineTaxResult _assess(GstCatalog? catalog, InvoiceLine line) {
    final classified = _classifiedLine(catalog, line);
    final rule = _selections[line] ?? _automaticRule(catalog, line);
    final result = checkInvoiceLine(classified, rule, _split);
    if (line.code.isEmpty &&
        classified.code.isNotEmpty &&
        _selections[line] == null) {
      return (
        verdict: TaxVerdict.needsReview,
        expected: result.expected,
        detail: 'Item classification suggested from the description. Confirm the suggested code to complete the check.',
      );
    }
    return result;
  }

  Widget _lineCard(GstCatalog? catalog, int index) {
    final line = _lines[index];
    final classified = _classifiedLine(catalog, line);
    final rules =
        catalog?.rulesFor(
          classified.code,
          parseInvoiceDate(_date.text.trim()),
          _split,
          roomValuePerDay: line.roomValuePerDay,
        ) ??
        [];
    final choice = _selections[line] ?? _automaticRule(catalog, line);
    final date = parseInvoiceDate(_date.text.trim());
    final catalogSplit = _split == InvoiceSplit.unknown
        ? InvoiceSplit.intraState
        : _split;
    final currentCandidates =
        catalog?.rulesFor(
          classified.code,
          date,
          catalogSplit,
          roomValuePerDay: classified.roomValuePerDay,
          codeSpecificOnly: true,
        ) ??
        const <GstRule>[];
    final lastReviewed = catalog?.reviewedThrough;
    final historical =
        currentCandidates.isEmpty &&
        date != null &&
        lastReviewed != null &&
        date.isAfter(lastReviewed);
    final candidateRules = historical
        ? catalog!.rulesFor(
            classified.code,
            lastReviewed,
            catalogSplit,
            roomValuePerDay: classified.roomValuePerDay,
            codeSpecificOnly: true,
          )
        : currentCandidates;
    final rateCandidates =
        candidateRules.map((rule) => rule.rate).toSet().toList()..sort();
    final suggestions = line.code.isEmpty
        ? catalog?.classify(line).map((match) => match.category).toList() ??
              const <GstCode>[]
        : const <GstCode>[];
    final result = _assess(catalog, line);
    final title = switch (result.verdict) {
      TaxVerdict.matches => 'Matches selected rule',
      TaxVerdict.mismatch => 'GST mismatch',
      TaxVerdict.needsReview => 'Needs review',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    line.description,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Edit item',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _edit(catalog, index),
                ),
                IconButton(
                  tooltip: 'Remove item',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () {
                    setState(() {
                      _selections.remove(line);
                      _lines.removeAt(index);
                      _confirmed = false;
                    });
                  },
                ),
              ],
            ),
            if (line.quantity != null) Text('Quantity · ${line.quantity}'),
            if (line.value != null)
              Text('Line amount · ${formatPaise(line.value!)}'),
            if (line.code.isNotEmpty) Text('HSN/SAC ${line.code}'),
            if (line.code.isEmpty && classified.code.isNotEmpty) ...[
              Text('Suggested HSN/SAC ${classified.code}'),
              TextButton(
                onPressed: () => setState(() {
                  _lines[index] = classified;
                  _selections.remove(line);
                }),
                child: const Text('Confirm suggested category'),
              ),
            ],
            if (line.charged != null)
              Text('GST charged · ${formatPaise(line.charged!)}'),
            if (line.central != null)
              Text('CGST · ${formatPaise(line.central!)}'),
            if (line.state != null)
              Text('SGST/UTGST · ${formatPaise(line.state!)}'),
            if (line.integrated != null)
              Text('IGST · ${formatPaise(line.integrated!)}'),
            if (line.printedRate != null)
              Text('Rate printed on bill · ${_number(line.printedRate)}%'),
            Row(
              children: [
                Icon(
                  switch (result.verdict) {
                    TaxVerdict.matches => Icons.check_circle,
                    TaxVerdict.mismatch => Icons.cancel,
                    TaxVerdict.needsReview => Icons.info_outline,
                  },
                  size: 32,
                  color: switch (result.verdict) {
                    TaxVerdict.matches => const Color(0xff09613c),
                    TaxVerdict.mismatch => Theme.of(context).colorScheme.error,
                    TaxVerdict.needsReview => Theme.of(
                      context,
                    ).colorScheme.onSurfaceVariant,
                  },
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            if (choice == null && rateCandidates.isNotEmpty) ...[
              Text(
                '${historical ? 'Last reviewed reference rates' : 'Catalog GST rates'} · ${rateCandidates.map((rate) => '${_number(rate)}%').join(' / ')}',
              ),
              if (historical)
                Text(
                  'Bill date is outside the verified goods schedule. Reference date: ${lastReviewed.toIso8601String().split('T').first}.',
                ),
              if (line.printedRate != null)
                Text(
                  rateCandidates.contains(line.printedRate)
                      ? 'The rate on this bill is among the catalog candidates.'
                      : 'The rate on this bill differs from the catalog candidates.',
                ),
            ],
            if (suggestions.isNotEmpty && choice == null)
              Text(
                'Possible classification: ${suggestions.take(3).map((entry) => '${entry.code} · ${entry.label}').join(' / ')}',
              ),
            if (choice == null && rules.isEmpty)
              Text(
                line.code == '996311' && line.roomValuePerDay == null
                    ? 'Enter the before-tax price per room per day to check hotel GST.'
                    : 'Confirm the tax split and enter a code and date covered by the bundled rules.',
              ),
            if (rules.isNotEmpty)
              TextButton(
                onPressed: () => _pickRule(rules, line),
                child: Text(
                  choice == null
                      ? 'Choose applicable rule'
                      : 'Change applicable rule',
                ),
              ),
            if (_split != InvoiceSplit.unknown &&
                rules.isEmpty &&
                (choice == null || choice.userSupplied))
              TextButton(
                onPressed: () => _enterReferenceRate(line),
                child: Text(
                  choice == null
                      ? 'Calculate with a reference rate'
                      : 'Edit reference rate',
                ),
              ),
            if (choice != null) ...[
              if (_selections[line] == null)
                const Text('Rate selected from the dated catalog'),

              Text('${_number(choice.rate)}% · ${choice.id}'),
              Text(result.detail),
              if (result.expected != null)
                Text('Expected GST · ${formatPaise(result.expected!)}'),
              TextButton(
                onPressed: () => launchUrl(
                  Uri.parse(choice.source),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Official rule'),
              ),
              if (choice.compensationCessSource != null &&
                  (line.cess ?? 0) != 0)
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse(choice.compensationCessSource!),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('Compensation cess notification'),
                ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Tax on goods and services')),
    body: FutureBuilder<GstCatalog>(
      future: _catalog,
      builder: (context, snapshot) {
        final catalog = snapshot.data;
        final results = _lines.map((line) => _assess(catalog, line)).toList();
        final unresolved = results
            .where((result) => result.verdict == TaxVerdict.needsReview)
            .length;
        final mismatches = results
            .where((result) => result.verdict == TaxVerdict.mismatch)
            .length;
        final checked = results.length - unresolved;
        final printed = parsePaise(_printed.text);
        final sum = _lines.fold(
          0,
          (total, line) => total + (line.charged ?? 0),
        );
        return SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.all(18),
                children: [
                  OutlinedButton.icon(
                    onPressed: _reading ? null : _import,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: Text(
                      _reading
                          ? 'Reading receipt…'
                          : (_readText == null
                                ? 'Import receipt photo'
                                : 'Scan another photo'),
                    ),
                  ),
                  if (_summary case final summary?) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tax read from the bill',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            if (summary.taxablePaise != null)
                              Text(
                                'Before GST · ${formatPaise(summary.taxablePaise!)}',
                              ),
                            if (summary.cgstPaise != null)
                              Text('CGST · ${formatPaise(summary.cgstPaise!)}'),
                            if (summary.igstPaise case final igst?)
                              Text('IGST · ${formatPaise(igst)}'),
                            if (summary.stateGstPaise != null)
                              Text(
                                '${summary.usesUtgst ? 'UTGST' : 'SGST'} · ${formatPaise(summary.stateGstPaise!)}',
                              ),
                            if (summary.cgstPaise != null &&
                                summary.stateGstPaise != null)
                              Text(
                                'Total GST read · ${formatPaise(summary.cgstPaise! + summary.stateGstPaise!)}',
                              ),
                            if (summary.summaryIssue != null)
                              Text(summary.summaryIssue!),
                          ],
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pushReplacement(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              ReceiptTaxPage(receiptText: _readText),
                        ),
                      ),
                      child: const Text('This is a restaurant bill'),
                    ),
                  ],
                  if (_readText != null) ...[
                    if (_itemIssue != null) Text(_itemIssue!),
                    Text(
                      _lines.isEmpty
                          ? 'No item rows could be read. Review the detected text or add the items from your bill.'
                          : '${_lines.length} item(s) read. Confirm the details below.',
                    ),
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
                  ],
                  if (snapshot.hasError)
                    const Text('The GST catalog could not be loaded.'),
                  if (!snapshot.hasData && !snapshot.hasError)
                    const LinearProgressIndicator(),
                  const Text(
                    'Review the scanned rows or add missing items. Use the date the applicable tax rule is determined by.',
                  ),
                  TextField(
                    controller: _date,
                    keyboardType: TextInputType.datetime,
                    decoration: const InputDecoration(
                      labelText: 'Tax date (YYYY-MM-DD)',
                    ),
                    onChanged: (_) => setState(_selections.clear),
                  ),
                  DropdownButtonFormField<InvoiceSplit>(
                    key: ValueKey(_split),
                    initialValue: _split,
                    decoration: const InputDecoration(
                      labelText: 'Tax charged on this invoice',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: InvoiceSplit.unknown,
                        child: Text('Select tax split'),
                      ),
                      DropdownMenuItem(
                        value: InvoiceSplit.intraState,
                        child: Text('CGST and SGST or UTGST'),
                      ),
                      DropdownMenuItem(
                        value: InvoiceSplit.interState,
                        child: Text('IGST'),
                      ),
                    ],
                    onChanged: (value) => setState(() {
                      _split = value ?? InvoiceSplit.unknown;
                      _selections.clear();
                    }),
                  ),
                  TextField(
                    controller: _printed,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Total GST (₹)',
                      helperText: _totalFromComponents
                          ? 'Calculated from detected CGST and SGST/UTGST'
                          : 'Total printed on the invoice',
                    ),
                    onChanged: (_) =>
                        setState(() => _totalFromComponents = false),
                  ),
                  const SizedBox(height: 12),
                  for (var i = 0; i < _lines.length; i++) _lineCard(catalog, i),
                  OutlinedButton.icon(
                    onPressed: _reading ? null : () => _edit(catalog),
                    icon: const Icon(Icons.add),
                    label: const Text('Add item'),
                  ),
                  if (_lines.isNotEmpty) ...[
                    CheckboxListTile(
                      title: const Text('All invoice lines are included.'),
                      value: _confirmed,
                      onChanged: (value) =>
                          setState(() => _confirmed = value ?? false),
                    ),
                    Text(
                      '$checked of ${_lines.length} lines checked · $mismatches mismatches',
                    ),
                    if (printed != null &&
                        _lines.every((line) => line.charged != null))
                      Text(
                        printed == sum
                            ? 'Item GST adds up to the bill total.'
                            : 'Item GST adds up to ${formatPaise(sum)}. The bill total is ${formatPaise(printed)}.',
                      ),
                    if (_confirmed &&
                        unresolved == 0 &&
                        mismatches == 0 &&
                        printed == sum)
                      const Text(
                        'All listed lines match the selected rules and reconcile with the invoice.',
                      ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class _ReferenceRateDialog extends StatefulWidget {
  const _ReferenceRateDialog({required this.split});

  final InvoiceSplit split;

  @override
  State<_ReferenceRateDialog> createState() => _ReferenceRateDialogState();
}

class _ReferenceRateDialogState extends State<_ReferenceRateDialog> {
  final _rate = TextEditingController();
  final _source = TextEditingController();
  bool _invalid = false;

  @override
  void dispose() {
    _rate.dispose();
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Reference rate'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Enter the total rate and its government source to check the arithmetic. The applicable rate still needs review.',
          ),
          TextField(
            controller: _rate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Total GST rate (%)'),
          ),
          TextField(
            controller: _source,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Government source URL',
            ),
          ),
          if (_invalid)
            const Text(
              'Enter a rate from 0% to 100% and an HTTPS government URL. For split tax, use a rate that divides evenly into two percentages with up to two decimals.',
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final rule = referenceRateRule(
            rate: _rate.text,
            source: _source.text,
            split: widget.split,
          );
          if (rule != null) {
            Navigator.pop(context, rule);
          } else {
            setState(() => _invalid = true);
          }
        },
        child: const Text('Calculate'),
      ),
    ],
  );
}

class _LineEditor extends StatefulWidget {
  const _LineEditor({this.line, this.catalog});

  final InvoiceLine? line;
  final GstCatalog? catalog;

  @override
  State<_LineEditor> createState() => _LineEditorState();
}

class _LineEditorState extends State<_LineEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _description,
      _code,
      _value,
      _charged,
      _rate,
      _central,
      _state,
      _integrated,
      _cess,
      _roomValue;
  late bool _inclusive;
  List<GstCode> _suggestions = [];

  @override
  void initState() {
    super.initState();
    final line = widget.line;
    _description = TextEditingController(text: line?.description);
    _code = TextEditingController(text: line?.code);
    _value = TextEditingController(text: _number(line?.value));
    _charged = TextEditingController(text: _number(line?.charged));
    _rate = TextEditingController(text: _number(line?.printedRate));
    _central = TextEditingController(text: _number(line?.central));
    _state = TextEditingController(text: _number(line?.state));
    _integrated = TextEditingController(text: _number(line?.integrated));
    _cess = TextEditingController(text: _number(line?.cess));
    _roomValue = TextEditingController(text: _number(line?.roomValuePerDay));
    _inclusive = line?.includesTax ?? false;
  }

  @override
  void dispose() {
    for (final controller in [
      _description,
      _code,
      _value,
      _charged,
      _rate,
      _central,
      _state,
      _integrated,
      _cess,
      _roomValue,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _browseCategories() async {
    final catalog = widget.catalog;
    if (catalog == null) return;
    final root = await showModalBottomSheet<GstCode>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _CategoryList(
        title: 'Goods and service categories',
        entries: catalog.categoryRoots,
      ),
    );
    if (root == null || !mounted) return;
    var selected = root;
    if (!root.service) {
      final heading = await showModalBottomSheet<GstCode>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _CategoryList(
          title: root.label,
          entries: catalog.categoryHeadings
              .where(
                (entry) => !entry.service && entry.code.startsWith(root.code),
              )
              .toList(),
        ),
      );
      if (heading == null || !mounted) return;
      selected = heading;
    }
    setState(() {
      _code.text = selected.code;
      _suggestions = catalog
          .search(selected.code)
          .where((entry) => entry.code != selected.code)
          .toList();
    });
  }

  Widget _amount(TextEditingController controller, String label) =>
      TextFormField(
        controller: controller,
        decoration: InputDecoration(labelText: label),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        validator: (text) =>
            text == null || text.trim().isEmpty || parsePaise(text) != null
            ? null
            : 'Enter a number.',
      );

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: Form(
      key: _form,
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            widget.line == null ? 'Add item' : 'Review item',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          TextFormField(
            controller: _description,
            decoration: const InputDecoration(labelText: 'Item description'),
            validator: (text) => text?.trim().isNotEmpty == true
                ? null
                : 'Enter the printed description.',
          ),
          TextFormField(
            controller: _code,
            decoration: const InputDecoration(labelText: 'HSN or SAC code'),
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            validator: (text) {
              final code = text?.replaceAll(RegExp(r'\s+'), '') ?? '';
              return code.isEmpty ||
                      RegExp(r'^(\d{4}|\d{6}|\d{8})$').hasMatch(code)
                  ? null
                  : 'Enter a 4-, 6-, or 8-digit code.';
            },
          ),
          TextButton(
            onPressed: widget.catalog == null
                ? null
                : () => setState(() {
                    final query = _code.text.trim().isEmpty
                        ? _description.text
                        : _code.text;
                    _suggestions = widget.catalog!.search(query);
                    if (_suggestions.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'No catalog result. Try a shorter description or a code prefix.',
                          ),
                        ),
                      );
                    }
                  }),
            child: const Text('Search HSN/SAC catalog'),
          ),
          TextButton(
            onPressed: widget.catalog == null ? null : _browseCategories,
            child: const Text('Browse all categories'),
          ),
          for (final entry in _suggestions)
            ListTile(
              title: Text('${entry.service ? 'SAC' : 'HSN'} ${entry.code}'),
              subtitle: Text(entry.label),
              onTap: () => setState(() {
                _code.text = entry.code;
                _suggestions = [];
              }),
            ),
          _amount(_value, 'Line value after discounts (₹)'),
          if (_code.text.replaceAll(' ', '') == '996311')
            _amount(_roomValue, 'Price before GST per room per day (₹)'),
          CheckboxListTile(
            title: const Text('Line value includes GST'),
            value: _inclusive,
            onChanged: (value) => setState(() => _inclusive = value ?? false),
          ),
          _amount(_charged, 'GST charged on this line (₹)'),
          _amount(_rate, 'Printed total rate (%) · optional'),
          ExpansionTile(
            title: const Text('Printed components · optional'),
            children: [
              _amount(_central, 'CGST (₹)'),
              _amount(_state, 'SGST or UTGST (₹)'),
              _amount(_integrated, 'IGST (₹)'),
              _amount(_cess, 'GST Compensation Cess (₹)'),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(
                context,
                InvoiceLine(
                  description: _description.text.trim(),
                  quantity: widget.line?.quantity,
                  code: _code.text.replaceAll(RegExp(r'\s+'), ''),
                  value: parsePaise(_value.text),
                  charged: parsePaise(_charged.text),
                  printedRate: parsePaise(_rate.text),
                  central: parsePaise(_central.text),
                  state: parsePaise(_state.text),
                  integrated: parsePaise(_integrated.text),
                  cess: parsePaise(_cess.text),
                  roomValuePerDay: parsePaise(_roomValue.text),
                  includesTax: _inclusive,
                ),
              );
            },
            child: const Text('Save item'),
          ),
        ],
      ),
    ),
  );
}

class _CategoryList extends StatelessWidget {
  const _CategoryList({required this.title, required this.entries});
  final String title;
  final List<GstCode> entries;

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: .8,
    builder: (context, controller) => ListView.builder(
      controller: controller,
      itemCount: entries.length + 1,
      itemBuilder: (context, index) {
        if (index == 0)
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Text(title, style: Theme.of(context).textTheme.titleLarge),
          );
        final entry = entries[index - 1];
        return ListTile(
          title: Text(entry.label),
          subtitle: Text('${entry.service ? 'SAC' : 'HSN'} ${entry.code}'),
          onTap: () => Navigator.pop(context, entry),
        );
      },
    ),
  );
}

import 'dart:convert';

import 'package:flutter/services.dart';

import 'receipt_tax.dart';

enum InvoiceSplit { unknown, intraState, interState }

typedef InvoiceDraft = ({
  DateTime? date,
  List<InvoiceLine> lines,
  int? printedGst,
  ReceiptTaxDraft summary,
  InvoiceSplit split,
  String? itemIssue,
});

class InvoiceLine {
  const InvoiceLine({
    this.description = '',
    this.quantity,
    this.code = '',
    this.value,
    this.charged,
    this.printedRate,
    this.central,
    this.state,
    this.integrated,
    this.cess,
    this.roomValuePerDay,
    this.includesTax = false,
  });

  final String description;
  final String? quantity;
  final String code;
  final int? value;
  final int? charged;
  final int? printedRate;
  final int? central;
  final int? state;
  final int? integrated;
  final int? cess;
  final int? roomValuePerDay;
  final bool includesTax;
}

final _invoiceRow = RegExp(
  r'^(.+?)[ \t]+(?:HSN\s*[:#]?\s*|SAC\s*[:#]?\s*)?(\d{4}|\d{6}|\d{8})[ \t]+(?:₹\s*)?([\d,]+\.\d{2})[ \t]+(\d{1,2}(?:\.\d{1,2})?)\s*%[ \t]+(?:₹\s*)?([\d,]+\.\d{2})$',
  caseSensitive: false,
);
final _receiptColumns = RegExp(
  r'^HSN\s+CODE\s+QTY\s+PRICE\s+DISC(?:OUNT)?\s+AMT$',
  caseSensitive: false,
);
final _receiptValues = RegExp(
  r'^(\d{4}|\d{6}|\d{8})\s+\d+(?:\.\d+)?\s+[\d,]+\.\d{2}\s+[\d,]+\.\d{2}\s+([\d,]+\.\d{2})$',
);
final _itemSectionEnd = RegExp(
  r'^(TOTAL|GST SUMMARY|TAX SUMMARY)\b',
  caseSensitive: false,
);

final _simpleBillHeader = RegExp(
  r'^(?:NAME|ITEM(?:\s+NAME)?|DESCRIPTION)\s+(?:QTY|QUANTITY)\s+(?:AMOUNT|AMT)$',
  caseSensitive: false,
);
final _simpleBillRow = RegExp(
  r'^(.+?)\s+(\d+(?:\.\d+)?)\s+(?:RS\.?\s*|₹\s*|INR\s*)?([\d,]+(?:\.\d{1,2})?)$',
  caseSensitive: false,
);
final _pricedBillHeader = RegExp(
  r'^(?:NO\.?\s*)?(?:NAME|ITEM(?:\s+NAME)?|DESCRIPTION)\s+(?:QTY|QUANTITY)\s+(?:PRICE|RATE)\s+(?:AMOUNT|AMT)$',
  caseSensitive: false,
);
final _pricedBillRow = RegExp(
  r'^(?:\d+\s+)?(.+?)\s+(\d+(?:\.\d+)?)\s+(?:RS\.?\s*|₹\s*)?([\d,]+(?:\.\d{1,2})?)\s+(?:RS\.?\s*|₹\s*)?([\d,]+(?:\.\d{1,2})?)$',
  caseSensitive: false,
);
final _simpleBillEnd = RegExp(
  r'^(?:SUB\s*TOTAL|TOTAL|CGST|SGST|UTGST|IGST|GRAND\s+TOTAL|GST\s+SUMMARY|TAX\s+SUMMARY)\b',
  caseSensitive: false,
);

List<InvoiceLine> _readSimpleBillRows(
  List<String> lines,
  int header, {
  bool priced = false,
}) {
  final rows = <InvoiceLine>[];
  for (final line
      in lines
          .skip(header + 1)
          .takeWhile((line) => !_simpleBillEnd.hasMatch(line))) {
    final match = (priced ? _pricedBillRow : _simpleBillRow).firstMatch(line);
    if (match != null &&
        RegExp(r'[A-Z]', caseSensitive: false).hasMatch(match[1]!)) {
      final value = parsePaise(match[priced ? 4 : 3]!);
      if (value != null)
        rows.add(
          InvoiceLine(description: match[1]!, quantity: match[2], value: value),
        );
    } else if (rows.isNotEmpty && RegExp(r'^\([^)]+\)$').hasMatch(line)) {
      final last = rows.removeLast();
      rows.add(
        InvoiceLine(
          description: '${last.description} $line',
          quantity: last.quantity,
          value: last.value,
        ),
      );
    }
  }
  return rows;
}

final _wideInvoiceHeader = RegExp(
  r'HSN\s*/\s*SAC.*RATE\s+QUANTITY\s+PER\s+RATE',
  caseSensitive: false,
);
final _wideInvoiceRow = RegExp(
  r'^\s*\d{1,3}\s+(.+?)\s+(\d{8}|\d{6}|\d{4})\s+([\d,]+\.\d{2})\s+(\d+(?:\.\d+)?)\s+[A-Z]+\s+([\d,]+\.\d{2})(?:\s+(\d{1,2}(?:\.\d{1,2})?)\s*%)?\s+([\d,]+\.\d{2})$',
  caseSensitive: false,
);

List<InvoiceLine> _readWideInvoiceRows(List<String> lines, int header) {
  final result = <InvoiceLine>[];
  for (final line
      in lines
          .skip(header + 1)
          .takeWhile(
            (line) => !RegExp(
              r'AMOUNT BEFORE TAX|PREPARED BY|TAX SUMMARY',
              caseSensitive: false,
            ).hasMatch(line),
          )) {
    final row = _wideInvoiceRow.firstMatch(line);
    if (row == null) continue;
    final quantity = double.tryParse(row[4]!);
    final unitNet = parsePaise(row[5]!);
    final net = parsePaise(row[7]!);
    if (quantity == null ||
        unitNet == null ||
        net == null ||
        (unitNet * quantity - net).abs() > quantity + 1)
      continue;
    result.add(
      InvoiceLine(
        description: row[1]!,
        code: row[2]!,
        quantity: row[4],
        value: net,
        printedRate: parsePaise(row[6] ?? ''),
      ),
    );
  }
  return result;
}

InvoiceDraft readInvoice(String text) {
  final summary = readReceiptTax(text);
  // Tesseract's alternate layout repeats the same receipt in a separate pass.
  final passes = text
      .split('\f')
      .map((pass) {
        final rows = <InvoiceLine>[];
        final lines = pass
            .split('\n')
            .map((line) => line.trim())
            .where((line) => line.isNotEmpty)
            .toList();
        final wideHeader = lines.indexWhere(_wideInvoiceHeader.hasMatch);
        // These wide tables have separate unit gross/net columns. The simple
        // row grammar below can misread one of those columns as a tax amount.
        // Only return rows from layouts whose fields are unambiguous.
        if (wideHeader >= 0) return _readWideInvoiceRows(lines, wideHeader);
        final simpleHeader = lines.indexWhere(_simpleBillHeader.hasMatch);
        if (simpleHeader >= 0) return _readSimpleBillRows(lines, simpleHeader);
        final pricedHeader = lines.indexWhere(_pricedBillHeader.hasMatch);
        if (pricedHeader >= 0)
          return _readSimpleBillRows(lines, pricedHeader, priced: true);
        for (final line in lines) {
          final row = _invoiceRow.firstMatch(line);
          if (row == null) continue;
          rows.add(
            InvoiceLine(
              description: row[1]!,
              code: row[2]!,
              value: parsePaise(row[3]!),
              printedRate: parsePaise(row[4]!),
              charged: parsePaise(row[5]!),
            ),
          );
        }
        if (rows.isNotEmpty) return rows;
        final header = lines.indexWhere(_receiptColumns.hasMatch);
        if (header < 0) return rows;
        final items = lines
            .skip(header + 1)
            .takeWhile((line) => !_itemSectionEnd.hasMatch(line))
            .toList();
        for (var i = 1; i < items.length; i++) {
          final values = _receiptValues.firstMatch(items[i]);
          final description = items[i - 1];
          if (values == null ||
              !RegExp(r'[a-z]', caseSensitive: false).hasMatch(description)) {
            continue;
          }
          rows.add(
            InvoiceLine(
              description: description,
              code: values[1]!,
              value: parsePaise(values[2]!),
            ),
          );
        }
        return rows;
      })
      .where((rows) => rows.isNotEmpty)
      .toList();
  // Match rows by normalized item identity before combining independent OCR
  // reads. Keep agreed and independently available fields; disputed values
  // remain editable instead of clearing the entire invoice.
  String identity(InvoiceLine line) =>
      line.description.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final lines = <InvoiceLine>[];
  String? itemIssue;
  if (passes.isNotEmpty) {
    final fullest = passes.reduce((a, b) => b.length > a.length ? b : a);
    final groups = [
      for (final rows in passes)
        <String, List<InvoiceLine>>{
          for (final id in rows.map(identity).toSet())
            id: rows.where((row) => identity(row) == id).toList(),
        },
    ];
    final occurrences = <String, int>{};
    final counts = <String, int>{};
    for (final row in fullest) {
      counts.update(identity(row), (value) => value + 1, ifAbsent: () => 1);
    }
    if (groups.any(
      (group) =>
          group.length != counts.length ||
          counts.entries.any(
            (entry) => group[entry.key]?.length != entry.value,
          ),
    )) {
      itemIssue = 'Some item rows differ between readings. Review the detected list against the bill.';
    }
    T? agreed<T>(Iterable<T?> values) {
      final present = values.whereType<T>().toSet();
      if (present.length > 1) {
        itemIssue = 'Some item values differ between readings. Review the blank or missing fields.';
      }
      return present.length == 1 ? present.single : null;
    }

    for (final row in fullest) {
      final id = identity(row);
      final index = occurrences.update(
        id,
        (value) => value + 1,
        ifAbsent: () => 0,
      );
      final reads = [
        for (final group in groups)
          if (group[id]?.length == counts[id]) group[id]![index],
      ];
      lines.add(
        InvoiceLine(
          description: row.description,
          quantity: agreed(reads.map((line) => line.quantity)),
          code:
              agreed(
                reads.map((line) => line.code.isEmpty ? null : line.code),
              ) ??
              '',
          value: agreed(reads.map((line) => line.value)),
          charged: agreed(reads.map((line) => line.charged)),
          printedRate: agreed(reads.map((line) => line.printedRate)),
        ),
      );
    }
  }
  final split = detectInvoiceSplit(text, summary);
  // A summary belongs to a line only if the sole line accounts for the
  // entire explicitly printed taxable value.
  if (lines.length == 1 &&
      itemIssue == null &&
      split == InvoiceSplit.intraState &&
      summary.summaryIssue == null &&
      lines.single.value != null &&
      lines.single.value == summary.taxablePaise) {
    final line = lines.single;
    final central = summary.cgstPaise!;
    final state = summary.stateGstPaise!;
    final a = parsePaise(summary.cgstRate ?? '');
    final b = parsePaise(summary.stateGstRate ?? '');
    lines[0] = InvoiceLine(
      description: line.description,
      quantity: line.quantity,
      code: line.code,
      value: line.value,
      charged: line.charged ?? central + state,
      printedRate: line.printedRate ?? (a != null && b != null ? a + b : null),
      central: central,
      state: state,
    );
  }
  return (
    date: summary.date,
    lines: lines,
    printedGst: summary.totalGstPaise,
    summary: summary,
    split: split,
    itemIssue: itemIssue,
  );
}

/// Identify restaurant-service receipts from the printed service code or
/// merchant/food descriptions. The tax percentage is deliberately excluded.
bool isRestaurantReceipt(String text) {
  final invoice = readInvoice(text);
  final codes = invoice.lines
      .map((line) => line.code)
      .where((code) => code.isNotEmpty);
  final restaurantCode = RegExp(r'^99633[12]$');
  if (codes.any((code) => !restaurantCode.hasMatch(code))) return false;
  if (codes.any(restaurantCode.hasMatch)) return true;
  final printedCode = RegExp(r'\b99633[12]\b');
  if (printedCode.hasMatch(text)) return true;
  final words = text.toUpperCase();
  final restaurantName = RegExp(
    r'\b(?:RESTAURANT|RESTO|CAFE|CAFÉ|BISTRO|EATERY|TAKE\s*AWAY|DINE\s*IN)\b',
  );
  final food = RegExp(
    r'\b(?:BIRYANI|MANDI|AMERICANO|CAPPUCCINO|PIZZA|BURGER|THALI|DOSA|COFFEE|NOODLES)\b',
  );
  final itemContext = RegExp(
    r'\b(?:TABLE|KOT|PARCEL|WAITER|DINE\s*IN|TAKE\s*AWAY)\b',
  );
  return restaurantName.hasMatch(words) ||
      food.hasMatch(words) && itemContext.hasMatch(words);
}

InvoiceSplit detectInvoiceSplit(String text, ReceiptTaxDraft summary) {
  final intra = summary.cgstPaise != null && summary.stateGstPaise != null;
  final inter = RegExp(
    r'^\s*(?:OUTPUT\s+)?IGST\b[^\n]*\d',
    caseSensitive: false,
    multiLine: true,
  ).hasMatch(text);
  return intra == inter
      ? InvoiceSplit.unknown
      : intra
      ? InvoiceSplit.intraState
      : InvoiceSplit.interState;
}

typedef GstCode = ({String code, String label, bool service});

class GstRule {
  const GstRule(
    this.id,
    this.description,
    this.rate,
    this.source, {
    required this.centralRate,
    required this.stateRate,
    this.restaurantPremises,
    this.compensationCessSource,
    this.userSupplied = false,
  });
  final String id;
  final String description;
  final int rate;
  final int centralRate;
  final int stateRate;
  final String source;
  final RestaurantPremises? restaurantPremises;
  final String? compensationCessSource;
  final bool userSupplied;
}

GstRule? referenceRateRule({
  required String rate,
  required String source,
  required InvoiceSplit split,
}) {
  final basisPoints = parsePaise(rate);
  final uri = Uri.tryParse(source.trim());
  if (basisPoints == null ||
      basisPoints > 10000 ||
      uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      !(uri.host.endsWith('.gov.in') || uri.host.endsWith('.nic.in')) ||
      split == InvoiceSplit.unknown ||
      (split == InvoiceSplit.intraState && basisPoints.isOdd)) {
    return null;
  }
  return GstRule(
    'User-entered reference rate',
    'Arithmetic check using the rate you supplied.',
    basisPoints,
    uri.toString(),
    centralRate: basisPoints ~/ 2,
    stateRate: basisPoints ~/ 2,
    userSupplied: true,
  );
}

const _serviceRateChange =
    'https://bcasonline.org/wp-content/uploads/2025/09/No.15-2025-Central-Tax-Rate.pdf';
const _hotelRateFaq =
    'https://www.pib.gov.in/PressReleasePage.aspx?PRID=2167151';
const _cess2025 =
    'https://egazette.gov.in/WriteReadData/2025/266219.pdf#page=33';
const _cess2026 =
    'https://gstcouncil.gov.in/sites/default/files/2026-01/monthly_newsletter_december_2025_1_0.pdf#page=4';

class GstCatalog {
  GstCatalog(this.codes, this.rates);

  final List<GstCode> codes;
  final Map<String, dynamic> rates;

  static Future<GstCatalog> load() async {
    final loaded = await Future.wait([
      rootBundle.loadString('assets/gst/hsn_sac.json'),
      rootBundle.loadString('assets/gst/gst_rates.json'),
    ]);
    final master = jsonDecode(loaded[0]) as Map<String, dynamic>;
    final codes = <GstCode>[
      for (final section in ['goods', 'services'])
        for (final entry in master[section] as List)
          (
            code: entry[0] as String,
            label: (entry[1] as List).join(' / '),
            service: section == 'services',
          ),
    ];
    return GstCatalog(codes, jsonDecode(loaded[1]) as Map<String, dynamic>);
  }

  List<GstCode> search(String raw) {
    final query = raw.trim().toLowerCase();
    if (query.length < 2) return [];
    if (RegExp(r'^[\d ]+$').hasMatch(query)) {
      final code = query.replaceAll(' ', '');
      return [
        ...codes.where((entry) => entry.code == code),
        ...codes.where(
          (entry) => entry.code != code && entry.code.startsWith(code),
        ),
      ].take(30).toList();
    }
    final words = query.split(RegExp(r'\s+'));
    return codes
        .where((entry) {
          final label = entry.label.toLowerCase();
          return words.every(label.contains);
        })
        .take(30)
        .toList();
  }

  List<GstRule> rulesFor(
    String rawCode,
    DateTime? date,
    InvoiceSplit split, {
    int? roomValuePerDay,
  }) {
    if (date == null || split == InvoiceSplit.unknown) return [];
    final code = rawCode.replaceAll(' ', '');
    final iso = date.toIso8601String().split('T').first;
    final service = codes.any((entry) => entry.code == code && entry.service);
    if (service &&
        (code == '996311' ||
            code.startsWith('99971') ||
            code.startsWith('99972') ||
            code.startsWith('99841') ||
            code.startsWith('99842'))) {
      if (iso.compareTo('2025-09-22') < 0 || iso.compareTo('2026-12-31') > 0) {
        return [];
      }
      if (code == '996311') {
        if (roomValuePerDay == null || roomValuePerDay <= 0) return [];
        if (roomValuePerDay <= 750000) {
          return const [
            GstRule(
              '9963 entry 7(i)',
              'Hotel accommodation at or below ₹7,500 before tax per room per day. The supplier must not take input tax credit for this supply.',
              500,
              _hotelRateFaq,
              centralRate: 250,
              stateRate: 250,
            ),
          ];
        }
        return const [
          GstRule(
            '9963 entry 7(vi)',
            'Hotel accommodation above ₹7,500 before tax per room per day.',
            1800,
            gstRateSchedule,
            centralRate: 900,
            stateRate: 900,
          ),
        ];
      }
      if (code.startsWith('99972')) {
        return const [
          GstRule(
            '9997 entry 35(i)',
            'Beauty or physical well-being service under group 99972. The supplier must not take input tax credit for this supply.',
            500,
            _serviceRateChange,
            centralRate: 250,
            stateRate: 250,
          ),
        ];
      }
      if (code.startsWith('99971')) {
        return const [
          GstRule(
            '9997 entry 35(ii)',
            'Washing, cleaning, dyeing or pressing service under group 99971.',
            1800,
            _serviceRateChange,
            centralRate: 900,
            stateRate: 900,
          ),
        ];
      }
      return const [
        GstRule(
          '9984 entry 22(ii)',
          'Standard domestic telecommunications or internet service. Confirm this is not a bundled supply with different tax treatment.',
          1800,
          gstRateSchedule,
          centralRate: 900,
          stateRate: 900,
        ),
      ];
    }
    if (code == '996331' || code == '996332') {
      if (iso.compareTo('2025-04-01') < 0 ||
          iso.compareTo('2026-12-31') > 0 ||
          split != InvoiceSplit.intraState) {
        return [];
      }
      return const [
        GstRule(
          '9963 entry 7(ii)',
          'Restaurant service outside specified premises, subject to the supplier not taking input tax credit.',
          500,
          gstRateSchedule,
          centralRate: 250,
          stateRate: 250,
          restaurantPremises: RestaurantPremises.outsideSpecified,
        ),
        GstRule(
          '9963 entry 7(vi)',
          'Restaurant service at specified premises.',
          1800,
          gstRateSchedule,
          centralRate: 900,
          stateRate: 900,
          restaurantPremises: RestaurantPremises.specified,
        ),
      ];
    }
    if (const {'998313', '998314'}.contains(code) &&
        split == InvoiceSplit.intraState &&
        iso.compareTo('2025-09-22') >= 0 &&
        iso.compareTo('2026-11-05') <= 0) {
      return const [
        GstRule(
          '9983 entry 21(ii)',
          'Standard domestic IT consulting, support, design or development services covered by the residual entry. Confirm no special or exempt treatment applies.',
          1800,
          gstRateSchedule,
          centralRate: 900,
          stateRate: 900,
        ),
      ];
    }
    if (!codes.any((entry) => entry.code == code && !entry.service) ||
        code.length < 4) {
      return [];
    }
    if (iso.compareTo('2025-09-22') < 0 ||
        iso.compareTo(rates['in_force_as_of'] as String) > 0) {
      return [];
    }
    final result = <({int specificity, GstRule rule})>[];
    final compensationCessSource = iso.compareTo('2026-02-01') >= 0
        ? _cess2026
        : code.startsWith('220210')
        ? _cess2025
        : null;
    for (final row in [
      ...rates['entries'] as List,
      ...rates['omitted'] as List,
    ]) {
      final omittedFrom = row['omitted_from'] as String?;
      if (omittedFrom != null && iso.compareTo(omittedFrom) >= 0) continue;
      var prefixes = (row['codes'] as List).cast<String>();
      var description = row['description'] as String;
      String? amendment;
      var applies = true;
      for (final change in row['amended_by'] as List? ?? []) {
        final before = iso.compareTo(change['from'] as String) < 0;
        if (!before) {
          amendment = change['by'] as String;
        } else {
          switch (change['change']) {
            case 'inserted':
              applies = false;
            case 'codes':
              prefixes = (change['previous'] as String)
                  .split(',')
                  .map((value) => value.replaceAll(RegExp(r'\s+'), ''))
                  .toList();
            case 'description':
              description = change['previous'] as String;
          }
        }
      }
      if (!applies ||
          (row['except'] as List).cast<String>().any(code.startsWith) ||
          (!prefixes.any(code.startsWith) && row['any_chapter'] != true)) {
        continue;
      }
      final tax =
          split == InvoiceSplit.interState && row['schedule'] != 'Exempt'
          ? 'https://egazette.gov.in/WriteReadData/2025/266211.pdf'
          : row['schedule'] == 'Exempt'
          ? 'https://egazette.gov.in/WriteReadData/2025/266210.pdf'
          : 'https://egazette.gov.in/WriteReadData/2025/266209.pdf';
      final sources = (rates['sources'] as List).where(
        (source) =>
            amendment != null &&
            (source['notification'] as String).startsWith(
              amendment.replaceFirst('CTR', 'Central Tax (Rate)'),
            ),
      );
      final specificity = prefixes
          .where(code.startsWith)
          .fold(
            0,
            (length, prefix) => prefix.length > length ? prefix.length : length,
          );
      result.add((
        specificity: specificity,
        rule: GstRule(
          amendment == null
              ? row['ref'] as String
              : '${row['ref']} · $amendment',
          description,
          ((row['gst'] as num) * 100).round(),
          sources.isEmpty ? tax : sources.first['url'] as String,
          centralRate: ((row['cgst'] as num) * 100).round(),
          stateRate: ((row['sgst_utgst'] as num) * 100).round(),
          compensationCessSource: compensationCessSource,
        ),
      ));
    }
    result.sort((left, right) {
      final specificFirst = right.specificity.compareTo(left.specificity);
      return specificFirst != 0
          ? specificFirst
          : left.rule.id.compareTo(right.rule.id);
    });
    return result.map((entry) => entry.rule).toList();
  }
}

typedef LineTaxResult = ({TaxVerdict verdict, int? expected, String detail});

LineTaxResult checkInvoiceLine(
  InvoiceLine line,
  GstRule? rule,
  InvoiceSplit split,
) {
  final value = line.value;
  final charged = line.charged;
  if (rule == null ||
      value == null ||
      value <= 0 ||
      charged == null ||
      split == InvoiceSplit.unknown) {
    return (
      verdict: TaxVerdict.needsReview,
      expected: null,
      detail: 'Confirm the tax treatment, applicable entry, line value and GST charged.',
    );
  }
  if (line.code.startsWith('24') ||
      line.code == '21069020' ||
      line.code.startsWith('87')) {
    return (
      verdict: TaxVerdict.needsReview,
      expected: null,
      detail: 'Confirm the valuation method and any special levies on this product before checking GST.',
    );
  }
  final cessCharged = (line.cess ?? 0) != 0;
  if (cessCharged && rule.compensationCessSource == null) {
    return (
      verdict: TaxVerdict.needsReview,
      expected: null,
      detail: 'This compensation cess rule is outside the verified date and product coverage.',
    );
  }
  final numerator = line.includesTax ? 10000 + rule.rate : 10000;
  int rounded(int rate) => (value * rate + numerator ~/ 2) ~/ numerator;
  final expected = split == InvoiceSplit.interState
      ? rounded(rule.rate)
      : rounded(rule.centralRate) + rounded(rule.stateRate);
  bool amountMatches(int amount, int rate) =>
      (amount * numerator - value * rate).abs() < numerator;
  int floor(int rate) => value * rate ~/ numerator;
  int ceil(int rate) => (value * rate + numerator - 1) ~/ numerator;
  final taxMatches = split == InvoiceSplit.interState
      ? amountMatches(charged, rule.rate)
      : charged >= floor(rule.centralRate) + floor(rule.stateRate) &&
            charged <= ceil(rule.centralRate) + ceil(rule.stateRate);
  final componentsMatch = split == InvoiceSplit.interState
      ? line.central == null &&
            line.state == null &&
            (line.integrated == null || line.integrated == charged)
      : line.integrated == null &&
            (line.central == null ||
                amountMatches(line.central!, rule.centralRate)) &&
            (line.state == null ||
                amountMatches(line.state!, rule.stateRate)) &&
            (line.central == null ||
                line.state == null ||
                line.central! + line.state! == charged);
  final rateMatches = line.printedRate == null || rule.rate == line.printedRate;
  final matches = taxMatches && componentsMatch && rateMatches && !cessCharged;
  if (rule.userSupplied) {
    return (
      verdict: TaxVerdict.needsReview,
      expected: expected,
      detail: matches
          ? 'The amounts match the reference rate you entered. Confirm that it applies to this item and date.'
          : 'The amounts differ from the calculation at the reference rate you entered. Confirm that the rate applies.',
    );
  }
  return (
    verdict: matches ? TaxVerdict.matches : TaxVerdict.mismatch,
    expected: expected,
    detail: cessCharged
        ? 'GST Compensation Cess is nil under the cited notification. The line shows a positive charge.'
        : matches
        ? 'The GST charged matches the selected rate within rounding.'
        : 'The printed rate, GST amount or component split differs from the selected rule.',
  );
}

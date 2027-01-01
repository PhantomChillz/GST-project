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

  InvoiceLine withCode(String code) => InvoiceLine(
    description: description,
    quantity: quantity,
    code: code,
    value: value,
    charged: charged,
    printedRate: printedRate,
    central: central,
    state: state,
    integrated: integrated,
    cess: cess,
    roomValuePerDay: roomValuePerDay,
    includesTax: includesTax,
  );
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

final _labeledCode = RegExp(
  r'\b(?:HSN(?:\s*/\s*SAC)?|SAC)(?:\s+CODE)?\s*[:#-]?\s*(\d{8}|\d{6}|\d{4})\b',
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
    final code = _labeledCode.firstMatch(line);
    // Some thermal bills print the code underneath each item or in its
    // description column. Associate only explicitly labelled codes.
    if (code != null &&
        line.substring(0, code.start).trim().isEmpty &&
        line.substring(code.end).trim().isEmpty &&
        rows.isNotEmpty) {
      final previous = rows.removeLast();
      rows.add(
        previous.withCode(
          previous.code.isEmpty || previous.code == code[1] ? code[1]! : '',
        ),
      );
      continue;
    }
    final clean = code == null
        ? line
        : line.replaceRange(code.start, code.end, ' ');
    final match = (priced ? _pricedBillRow : _simpleBillRow).firstMatch(clean);
    if (match != null &&
        RegExp(r'[A-Z]', caseSensitive: false).hasMatch(match[1]!)) {
      final value = parsePaise(match[priced ? 4 : 3]!);
      if (value != null)
        rows.add(
          InvoiceLine(
            description: match[1]!.trim(),
            quantity: match[2],
            code: code?[1] ?? '',
            value: value,
          ),
        );
    } else if (rows.isNotEmpty && RegExp(r'^\([^)]+\)$').hasMatch(line)) {
      final last = rows.removeLast();
      rows.add(
        InvoiceLine(
          description: '${last.description} $line',
          quantity: last.quantity,
          code: last.code,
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
  if (lines.length == 1 && lines.single.code.isEmpty) {
    final printed = _labeledCode
        .allMatches(text)
        .map((match) => match[1]!)
        .toSet();
    if (printed.length == 1) lines[0] = lines.single.withCode(printed.single);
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

typedef RestaurantBillAssessment = ({
  TaxVerdict verdict,
  String title,
  String explanation,
  int? chargedPaise,
  int? chargedRate,
  int? expectedRate,
});

RestaurantPremises restaurantPremisesFromReceipt(String text) {
  // Require a statement about the billed location. A hotel name or a GST
  // percentage alone cannot establish which restaurant entry applies.
  final standalone = RegExp(
    r'^\s*(?:restaurant type\s*:\s*)?standalone restaurant\s*$',
    caseSensitive: false,
    multiLine: true,
  ).hasMatch(text);
  final specified = RegExp(
    r'^\s*GST specified premises\s*:\s*yes\s*$',
    caseSensitive: false,
    multiLine: true,
  ).hasMatch(text);
  if (standalone == specified) return RestaurantPremises.unknown;
  return standalone
      ? RestaurantPremises.outsideSpecified
      : RestaurantPremises.specified;
}

/// Check the amounts independently of the rate read by OCR.
RestaurantBillAssessment assessRestaurantBill(
  ReceiptTaxDraft bill,
  List<InvoiceLine> items, {
  RestaurantPremises premises = RestaurantPremises.unknown,
}) {
  final base = bill.taxablePaise;
  final central = bill.cgstPaise;
  final state = bill.stateGstPaise;
  final charged = central == null || state == null
      ? bill.igstPaise
      : central + state;
  RestaurantBillAssessment result(
    String title,
    String explanation, {
    TaxVerdict verdict = TaxVerdict.needsReview,
    int? chargedRate,
    int? expectedRate,
  }) => (
    title: title,
    explanation: explanation,
    chargedPaise: charged,
    verdict: verdict,
    chargedRate: chargedRate,
    expectedRate: expectedRate,
  );

  final issue = bill.summaryIssue;
  if ((bill.igstPaise ?? 0) > 0 || (issue?.contains('IGST') ?? false)) {
    return result(
      'Check the GST split',
      'The bill lists IGST. This restaurant check uses CGST plus SGST or UTGST. The itemised tax check can help with the IGST charge.',
    );
  }
  if (base == null || base <= 0 || central == null || state == null) {
    return result(
      'Tax details are missing',
      'Scan the full bill again with the subtotal and both GST lines visible.',
    );
  }
  if (bill.date == null) {
    return result(
      'Bill date is unclear',
      'Scan the bill with the date visible, or correct it in Bill details.',
    );
  }
  if (bill.date!.isBefore(DateTime.utc(2019, 10, 1))) {
    return result(
      'Bill date is outside coverage',
      'The restaurant check covers bills dated 1 October 2019 onward.',
    );
  }
  if (issue != null &&
      !issue.contains('full subtotal') &&
      !issue.startsWith('The printed total GST differs')) {
    return result(
      'GST could not be confirmed',
      'The bill has conflicting amounts or multiple tax types. The itemised breakdown can help explain the charge.',
    );
  }
  if (bill.totalGstPaise != null && bill.totalGstPaise != charged) {
    return result(
      'GST totals don’t match',
      'The GST lines add up to ${formatPaise(charged!)}. The bill lists ${formatPaise(bill.totalGstPaise!)} as total GST.',
      verdict: TaxVerdict.mismatch,
    );
  }

  bool matches(int amount, int rate) => [
    central,
    state,
  ].every((tax) => (tax * 10000 - amount * rate).abs() < 10000);
  if (matches(base, 250) || matches(base, 900)) {
    final rate = matches(base, 250) ? 5 : 18;
    final expected = switch (premises) {
      RestaurantPremises.outsideSpecified => 5,
      RestaurantPremises.specified => 18,
      RestaurantPremises.unknown => null,
    };
    final printedRates = [bill.cgstRate, bill.stateGstRate].whereType<String>();
    if (printedRates.any((value) => double.tryParse(value) != rate / 2)) {
      return result(
        'Printed rate is unclear',
        'The amounts add up to $rate%. A clearer photo can confirm the percentage on the bill.',
        chargedRate: rate,
        expectedRate: expected,
      );
    }
    if (expected != null && expected != rate) {
      final expectedTax = ((base * expected * 50 + 5000) ~/ 10000) * 2;
      return result(
        'GST rate doesn’t match',
        'Expected GST is ${formatPaise(expectedTax)}, split into ${formatPaise(expectedTax ~/ 2)} CGST and ${formatPaise(expectedTax ~/ 2)} ${bill.usesUtgst ? 'UTGST' : 'SGST'}.',
        verdict: TaxVerdict.mismatch,
        chargedRate: rate,
        expectedRate: expected,
      );
    }
    if (rate == 18 && expected == null) {
      return result(
        '18% GST charged',
        'Standalone restaurants usually charge 5%. Some hotel restaurants charge 18%. This bill leaves the restaurant type unclear.',
        chargedRate: rate,
      );
    }
    return result(
      'GST looks right',
      expected == null ? 'The amount matches the usual 5% restaurant rate.' : 'The amount matches the rate for the restaurant type shown on the bill.',
      verdict: TaxVerdict.matches,
      chargedRate: rate,
      expectedRate: expected ?? rate,
    );
  }

  final expected = ((base * 250 + 5000) ~/ 10000) * 2;
  final drinks = RegExp(
    r'\b(?:soft\s*drinks?|soda|cola|beverages?)\b',
    caseSensitive: false,
  );
  final drinkItems = items
      .where((item) => drinks.hasMatch(item.description))
      .toList();
  if (drinkItems.isNotEmpty &&
      items.every((item) => item.value != null) &&
      items.fold<int>(0, (sum, item) => sum + item.value!) == base) {
    final drinkTotal = drinkItems.fold<int>(
      0,
      (sum, item) => sum + item.value!,
    );
    final foodTotal = base - drinkTotal;
    final expectedFoodTax = ((foodTotal * 250 + 5000) ~/ 10000) * 2;
    // This is a possible explanation only. Some receipts print components
    // rounded to one decimal, and an item name cannot establish its tax.
    if (drinkTotal > 0 &&
        foodTotal > 0 &&
        [
          central,
          state,
        ].every((tax) => (tax * 10000 - foodTotal * 250).abs() <= 50000)) {
      return result(
        'GST appears to cover the food',
        '5% on the ${formatPaise(foodTotal)} of food comes to about ${formatPaise(expectedFoodTax)}, close to what you paid. The tax on the ${formatPaise(drinkTotal)} of drinks is unclear.',
      );
    }
  }
  return result(
    'The bill leaves the GST unexplained',
    'The bill charged ${formatPaise(charged!)} in GST. At the usual 5% restaurant rate, the whole subtotal would show about ${formatPaise(expected)} in GST. '
        'The bill leaves it unclear which items were taxed.',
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

typedef ClassificationMatch = ({GstCode category, String evidence, bool exact});

String _classificationText(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

// Consumer terms for tariff descriptions that use formal terminology.
// These map to catalog headings only; rates are always looked up independently.
const _categoryAliases = <String, String>{
  'laptop': '8471',
  'notebook computer': '8471',
  'desktop computer': '8471',
  'smartphone': '851713',
  'mobile phone': '851713',
  'haircut': '999721',
  'hair cut': '999721',
  'barber': '999721',
  'computer repair': '998713',
  'laptop repair': '998713',
  'hotel room': '996311',
  'room accommodation': '996311',
  'restaurant service': '996331',
  'takeaway food': '996331',
  'internet service': '998422',
  'courier service': '996812',
  'accounting service': '998222',
  'financial audit': '998221',
  'rice': '1006',
  'coffee beans': '0901',
  't shirt': '6109',
  'new tyre': '4011',
};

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
    this.requiresContext = false,
    this.specificity = 0,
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
  final bool requiresContext;
  final int specificity;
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

const _serviceScheduleSource =
    'https://idtc-icai.s3.amazonaws.com/download/gstlaw/NOTIFICATION%20NO.%2011_2017-CENTRAL%20TAX%20%28RATE%291759323163.pdf';

// Standard taxable entries in the consolidated 11/2017 service schedule.
// Exemptions, reverse charge and special supplies require their own evidence.
const _standardServiceEntries = <String, (String, String)>{
  '9954': (
    '3',
    'Taxable residual construction service; land valuation and housing conditions require review',
  ),
  '9963': (
    '7',
    'Taxable residual accommodation or food service; restaurant, hotel and catering entries require review',
  ),
  '9966': (
    '10(iii)',
    'Taxable residual rental of transport with operator; mode and charging conditions require review',
  ),
  '9987': (
    '25(ii)',
    'Taxable residual maintenance, repair or installation; confirm exclusions',
  ),
  '9988': (
    '26',
    'Taxable residual manufacturing or job work on another person’s goods; product-specific rates require review',
  ),
  '9991': (
    '29',
    'Taxable public administration service; applicable government exemptions and reverse charge require review',
  ),
  '9996': (
    '34(vi)',
    'Taxable residual recreation, cultural or sporting service; admission and exemption conditions require review',
  ),
  '9997': (
    '35(ii)',
    'Taxable residual personal or miscellaneous service; confirm beauty or physical well-being exclusions',
  ),
  '9961': ('5', 'Wholesale commission or brokerage service'),
  '9962': ('6', 'Retail trade service for a fee or commission'),
  '9967': ('11', 'Ordinary transport support services'),
  '9968': ('12', 'Taxable postal, courier or delivery service'),
  '9969': (
    '13',
    'Taxable distribution service; qualifying utilities may be exempt',
  ),
  '9971': (
    '15(vii)',
    'Taxable financial or related residual service; insurance and exemptions require separate review',
  ),
  '9972': (
    '16(iii)',
    'Taxable real estate residual service; confirm rental and exemption conditions',
  ),
  '9973': (
    '17(viii)',
    'Taxable residual leasing or rental; some leases follow the rate of the underlying goods',
  ),
  '9981': ('19', 'Taxable research and development service'),
  '9982': ('20', 'Taxable legal, accounting or auditing service'),
  '9983': (
    '21(ii)',
    'Taxable residual professional or business service; special entries may apply',
  ),
  '9984': (
    '22(ii)',
    'Taxable residual telecommunications, broadcasting or information service; special entries require review',
  ),
  '9985': (
    '23',
    'Taxable ordinary business support service; tour operators and other exceptions require review',
  ),
  '9989': (
    '27',
    'Taxable residual manufacturing, publishing or materials recovery service',
  ),
  '9992': (
    '30',
    'Taxable education service; qualifying education may be exempt',
  ),
  '9993': (
    '31',
    'Taxable health or social care service; qualifying healthcare may be exempt',
  ),
  '9994': (
    '32(ii)',
    'Taxable residual waste or environmental service; specialised treatment can differ',
  ),
  '9995': ('33', 'Taxable membership organisation service'),
  '9998': (
    '36',
    'Taxable domestic service; exempt supplies require separate review',
  ),
  '9999': (
    '37',
    'Taxable extraterritorial organisation service; applicability requires review',
  ),
};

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

  DateTime get reviewedThrough =>
      DateTime.parse(rates['in_force_as_of'] as String);

  List<GstCode> get categoryHeadings =>
      codes.where((entry) => entry.code.length == 4).toList();

  List<GstCode> get categoryRoots => codes
      .where(
        (entry) =>
            entry.service ? entry.code.length == 4 : entry.code.length == 2,
      )
      .toList();

  final _classificationCache = <String, List<ClassificationMatch>>{};

  List<ClassificationMatch> classify(InvoiceLine line) {
    final key = '${line.code}|${_classificationText(line.description)}';
    return _classificationCache.putIfAbsent(key, () => _classify(line));
  }

  List<ClassificationMatch> _classify(InvoiceLine line) {
    final printed = line.code.replaceAll(RegExp(r'\s+'), '');
    if (printed.isNotEmpty) {
      return codes
          .where((entry) => entry.code == printed)
          .map(
            (entry) => (
              category: entry,
              evidence: 'Code read from the bill',
              exact: true,
            ),
          )
          .toList();
    }
    final query = _classificationText(line.description);
    if (query.isEmpty) return [];
    final alias = _categoryAliases[query];
    if (alias != null) {
      return codes
          .where((entry) => entry.code == alias)
          .map(
            (entry) => (
              category: entry,
              evidence: 'Matched item description',
              exact: false,
            ),
          )
          .toList();
    }
    final exact = codes
        .where(
          (entry) =>
              entry.code.length >= 4 &&
              entry.label
                  .split(' / ')
                  .any((label) => _classificationText(label) == query),
        )
        .toList();
    if (exact.isNotEmpty) {
      return exact
          .take(8)
          .map(
            (entry) => (
              category: entry,
              evidence: 'Catalog description match',
              exact: false,
            ),
          )
          .toList();
    }
    final words = query
        .split(' ')
        .where(
          (word) =>
              word.length > 2 &&
              !const {
                'the',
                'and',
                'for',
                'with',
                'service',
                'services',
                'product',
                'products',
              }.contains(word),
        )
        .toSet();
    if (words.isEmpty) return [];
    final candidates = <({GstCode entry, int score})>[];
    for (final entry in codes) {
      if (entry.code.length < 4) continue;
      final label = _classificationText(entry.label);
      final labelWords = label.split(' ').toSet();
      if (!words.every(labelWords.contains)) continue;
      final score =
          words.length * 100 -
          labelWords.length +
          (label.startsWith(query) ? 30 : 0);
      candidates.add((entry: entry, score: score));
    }
    candidates.sort((a, b) {
      final score = b.score.compareTo(a.score);
      return score == 0 ? a.entry.code.compareTo(b.entry.code) : score;
    });
    return candidates
        .take(8)
        .map(
          (item) => (
            category: item.entry,
            evidence: 'Possible description match',
            exact: false,
          ),
        )
        .toList();
  }

  /// Select a rate only from code-specific entries. Keep competing rates
  /// unresolved; the printed percentage is never evidence for classification.
  GstRule? selectRule(InvoiceLine line, DateTime? date, InvoiceSplit split) {
    if (line.code.isEmpty) return null;
    var rules = rulesFor(
      line.code,
      date,
      split == InvoiceSplit.unknown ? InvoiceSplit.intraState : split,
      codeSpecificOnly: true,
      roomValuePerDay: line.roomValuePerDay,
    );
    if (rules.length > 1) {
      // A more specific tariff entry is eligible for automatic selection only
      // when the description independently supports that code.
      final match = classify(line.withCode(''));
      final supported =
          match.length == 1 &&
          match.single.evidence != 'Possible description match' &&
          line.code.startsWith(match.single.category.code);
      if (supported) {
        final highest = rules
            .map((rule) => rule.specificity)
            .reduce((a, b) => a > b ? a : b);
        rules = rules.where((rule) => rule.specificity == highest).toList();
      }
    }
    if (rules.length != 1 ||
        rules.single.restaurantPremises != null ||
        rules.single.requiresContext)
      return null;
    final rule = rules.single;
    if (RegExp(
      r'pre.packaged|labelled|provided that|subject to|excluding|other than|exceeding|not exceeding|value of supply',
      caseSensitive: false,
    ).hasMatch(rule.description))
      return null;
    return rule;
  }

  List<GstRule> rulesFor(
    String rawCode,
    DateTime? date,
    InvoiceSplit split, {
    int? roomValuePerDay,
    bool codeSpecificOnly = false,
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
      return [
        GstRule(
          '9963 entry 7(ii)',
          'Restaurant service outside specified premises, ${restaurantCreditCondition(date)}.',
          500,
          iso.compareTo('2026-11-01') >= 0
              ? restaurantService2026
              : gstRateSchedule,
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
    if (service &&
        code.length >= 4 &&
        iso.compareTo('2025-09-22') >= 0 &&
        iso.compareTo('2026-11-05') <= 0) {
      final heading = code.substring(0, 4);
      if (heading == '9986') {
        return const [
          GstRule(
            '11/2017 entry 24(i)',
            'Eligible agricultural, forestry, fishing or animal husbandry support as defined in the entry.',
            0,
            _serviceScheduleSource,
            centralRate: 0,
            stateRate: 0,
            requiresContext: true,
          ),
          GstRule(
            '11/2017 entry 24(iii)',
            'Taxable residual mining and utility support services; confirm the activity and exclusions.',
            1800,
            _serviceScheduleSource,
            centralRate: 900,
            stateRate: 900,
            requiresContext: true,
          ),
        ];
      }
      if (code == '997132' || code == '997133') {
        return [
          GstRule(
            'Individual life/health insurance exemption',
            'Qualifying individual life or health insurance policies; group insurance is different.',
            0,
            'https://www.gstcouncil.gov.in/sites/default/files/2025-09/faq_0.pdf',
            centralRate: 0,
            stateRate: 0,
            requiresContext: true,
          ),
          GstRule(
            'Taxable insurance residual',
            'Insurance supply outside the individual policy exemption; confirm policy type.',
            1800,
            _serviceScheduleSource,
            centralRate: 900,
            stateRate: 900,
            requiresContext: true,
          ),
        ];
      }
      if ((heading == '9968' && code != '996811' && code != '996812' ||
              heading == '9966') &&
          iso.compareTo('2026-11-01') >= 0) {
        return [
          const GstRule(
            '06/2026 conditional merit rate',
            'Eligible delivery through an e-commerce operator or eligible electric vehicle rental. Confirm the specific entry and credit conditions.',
            500,
            restaurantService2026,
            centralRate: 250,
            stateRate: 250,
            requiresContext: true,
          ),
          const GstRule(
            'Standard taxable service',
            'Standard residual transport rental or delivery service; confirm applicable conditions.',
            1800,
            _serviceScheduleSource,
            centralRate: 900,
            stateRate: 900,
            requiresContext: true,
          ),
        ];
      }
      final entry = _standardServiceEntries[heading];
      if (entry != null) {
        return [
          GstRule(
            '11/2017 entry ${entry.$1}',
            entry.$2,
            1800,
            _serviceScheduleSource,
            centralRate: 900,
            stateRate: 900,
            requiresContext: true,
          ),
        ];
      }
      if (heading == '9964' || heading == '9965') {
        return [
          GstRule(
            'Transport merit rate',
            'Eligible domestic passenger or goods transport with the applicable input-credit conditions.',
            500,
            _serviceScheduleSource,
            centralRate: 250,
            stateRate: 250,
            requiresContext: true,
          ),
          GstRule(
            'Transport standard rate',
            'Eligible domestic transport at the standard rate; confirm mode, class and supplier option.',
            1800,
            _serviceScheduleSource,
            centralRate: 900,
            stateRate: 900,
            requiresContext: true,
          ),
        ];
      }
      if (code.startsWith('99871')) {
        return [
          GstRule(
            '11/2017 entry 25(ii)',
            'Ordinary repair and maintenance; confirm special repair exclusions.',
            1800,
            _serviceScheduleSource,
            centralRate: 900,
            stateRate: 900,
            requiresContext: true,
          ),
        ];
      }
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
      if (codeSpecificOnly && row['any_chapter'] == true) continue;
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
          specificity: specificity,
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
  if (rule == null || value == null || value <= 0 || charged == null) {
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
  if (split == InvoiceSplit.unknown) {
    final total = rounded(rule.rate);
    final observed =
        (charged * numerator - value * rule.rate).abs() < numerator * 2;
    return (
      verdict: TaxVerdict.needsReview,
      expected: total,
      detail:
          '${observed ? 'Total GST is consistent with this rate within rounding.' : 'Total GST differs from this rate.'} The CGST/SGST or IGST split could not be confirmed.',
    );
  }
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

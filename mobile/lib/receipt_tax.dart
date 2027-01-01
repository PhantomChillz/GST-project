enum RestaurantPremises { unknown, outsideSpecified, specified }

enum TaxVerdict { matches, mismatch, needsReview }

const gstRateSchedule =
    'https://cbic-gst.gov.in/hindi/gst-goods-services-rates.html';
const specifiedPremisesNotification =
    'https://gstcouncil.gov.in/sites/default/files/2025-01/ctr05-2025.pdf';
const restaurantService2026 =
    'https://egazette.gov.in/WriteReadData/2026/277456.pdf';
String restaurantCreditCondition(DateTime day) =>
    day.isBefore(DateTime.utc(2026, 11, 1))
    ? 'subject to the applicable input-tax-credit restriction'
    : 'subject to the input-tax-credit restriction with the permitted same-line restaurant-service credit exception';
const restaurantServiceCircular =
    'https://cbic-gst.gov.in/pdf/Circular-No-164-2021-GST.pdf';

final _ruleStart = DateTime.utc(2019, 10, 1);

class ReceiptTaxDraft {
  const ReceiptTaxDraft({
    this.date,
    this.taxablePaise,
    this.cgstPaise,
    this.stateGstPaise,
    this.igstPaise,
    this.totalGstPaise,
    this.cgstRate,
    this.stateGstRate,
    this.summaryIssue,
    this.usesUtgst = false,
  });

  final DateTime? date;
  final int? taxablePaise;
  final int? cgstPaise;
  final int? stateGstPaise;
  final int? igstPaise;
  final int? totalGstPaise;
  final String? cgstRate;
  final String? stateGstRate;
  final String? summaryIssue;
  final bool usesUtgst;
}

class RestaurantTaxResult {
  const RestaurantTaxResult(
    this.verdict,
    this.reason, {
    this.chargedPaise,
    this.expectedComponentPaise,
    this.expectedRate,
  });

  final TaxVerdict verdict;
  final String reason;
  final int? chargedPaise;
  final int? expectedComponentPaise;
  final int? expectedRate;
}

RestaurantTaxResult checkRestaurantTax({
  required DateTime? date,
  required int? taxablePaise,
  required int? cgstPaise,
  required int? stateGstPaise,
  required RestaurantPremises premises,
  required bool singleRestaurantService,
  String? cgstRate,
  String? stateGstRate,
  int? printedTotalPaise,
  bool usesUtgst = false,
}) {
  final charged = cgstPaise == null || stateGstPaise == null
      ? null
      : cgstPaise + stateGstPaise;
  RestaurantTaxResult review(String reason) => RestaurantTaxResult(
    TaxVerdict.needsReview,
    reason,
    chargedPaise: charged,
  );

  if (date == null) return review('Enter the invoice date as YYYY-MM-DD.');
  final day = DateTime.utc(date.year, date.month, date.day);
  if (day.isBefore(_ruleStart)) {
    return review('This rule set applies from 1 October 2019.');
  }
  if (taxablePaise == null ||
      taxablePaise <= 0 ||
      cgstPaise == null ||
      stateGstPaise == null ||
      cgstPaise < 0 ||
      stateGstPaise < 0) {
    return review(
      'Enter the taxable value before GST and the two tax amounts as printed on the bill.',
    );
  }
  if (premises == RestaurantPremises.unknown || !singleRestaurantService) {
    final standard = checkRestaurantTax(
      date: date,
      taxablePaise: taxablePaise,
      cgstPaise: cgstPaise,
      stateGstPaise: stateGstPaise,
      premises: RestaurantPremises.outsideSpecified,
      singleRestaurantService: true,
      cgstRate: cgstRate,
      stateGstRate: stateGstRate,
      printedTotalPaise: printedTotalPaise,
      usesUtgst: usesUtgst,
    );
    final hotel = (taxablePaise * 900 + 5000) ~/ 10000;
    return RestaurantTaxResult(
      TaxVerdict.needsReview,
      'For a regular restaurant, the expected GST is 5% '
      '(${formatPaise(standard.expectedComponentPaise!)} each): '
      '${standard.verdict == TaxVerdict.matches ? 'amounts match' : 'amounts differ'}. '
      'For a qualifying hotel restaurant, 18% would be '
      '${formatPaise(hotel)} each. '
      '${!singleRestaurantService ? 'Check whether the full subtotal is taxable restaurant service; other items may have different treatment.' : 'Select the restaurant type if you know it.'}',
      chargedPaise: charged,
    );
  }

  final overallRate = premises == RestaurantPremises.specified ? 18 : 5;
  final componentBasisPoints = overallRate * 50;
  final expected = (taxablePaise * componentBasisPoints + 5000) ~/ 10000;
  final exactComponent = taxablePaise * componentBasisPoints;
  final stateTax = usesUtgst ? 'UTGST' : 'SGST';
  final rule = premises == RestaurantPremises.specified
      ? 'Restaurant service at specified premises is taxed at 18% under heading 9963, entry 7(vi).'
      : 'Restaurant service outside specified premises is taxed at 5% under heading 9963, entry 7(ii), ${restaurantCreditCondition(day)}. Qualifying takeaway is restaurant service.';
  // One paise covers rounding a fraction of a paise up or down on the summary.
  final amountsMatch =
      (cgstPaise * 10000 - exactComponent).abs() < 10000 &&
      (stateGstPaise * 10000 - exactComponent).abs() < 10000;
  final rateMatches = [cgstRate, stateGstRate].whereType<String>().every(
    (rate) => double.tryParse(rate.trim()) == componentBasisPoints / 100,
  );
  final totalMatches =
      printedTotalPaise == null || printedTotalPaise == charged;
  final matches = amountsMatch && rateMatches && totalMatches;
  final resultText = [
    if (!amountsMatch)
      'The CGST or $stateTax amount differs from the expected split.',
    if (!rateMatches)
      'A printed GST percentage differs from the applicable rate.',
    if (!totalMatches)
      'The printed GST total differs from the sum of CGST and $stateTax.',
    if (matches) 'The CGST and $stateTax amounts match the expected split.',
  ].join(' ');
  return RestaurantTaxResult(
    matches ? TaxVerdict.matches : TaxVerdict.mismatch,
    '$rule $resultText',
    chargedPaise: charged,
    expectedComponentPaise: expected,
    expectedRate: overallRate,
  );
}

final _amount = RegExp(
  r'^(?:\d{1,9}|\d{1,3}(?:,\d{3}){1,2}|\d{1,2}(?:,\d{2}){1,3},\d{3})(?:\.\d{1,2})?$',
);
final _tokens = RegExp(r'(?<![A-Z0-9])\d[\d,]*(?:\.\d{1,2})?%?(?![A-Z0-9.])');
final _iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
final _printedDate = RegExp(
  r'\b(?:INVOICE\s*DATE|BILL\s*DATE|DATE)\s*[:#-]?\s*(\d{1,4})[-/.](\d{1,2})[-/.](\d{2,4})(?!\d|[-/.]\d)',
);
final _namedPrintedDate = RegExp(
  r'\b(?:INVOICE\s*DATE|BILL\s*DATE|DATE)\s*[:#-]?\s*(\d{1,2})[-/ ]([A-Z]{3,9})[-/ ,]+(\d{2,4})(?!\d)',
);
final _beforeTax = RegExp(
  r'\bAMOUNT\s+BEFORE\s+TAX\s*[:#-]?\s*(?:₹\s*)?([\d,]+(?:\.\d{1,2})?)(?![\d.])',
);
final _outputTax = RegExp(
  r'\bOUTPUT\s+(CGST|SGST|UTGST)\s*@?\s*(\d{1,2}(?:\.\d{1,2})?)\s*%\s*[:#-]?\s*(?:₹\s*)?([\d,]+\.\d{2})(?![\d.])',
);
final _taxableLabel = RegExp(
  r'^(?:(?:NET\s+)?TAXABLE\s*(?:VALUE|AMOUNT|AMT|TOTAL)?|SUB\s*TOTAL)\s*[:#-]?\s*',
);
final _taxLabel = RegExp(r'^(CGST|SGST|UTGST|IGST)\b\s*');
final _summaryLabels = RegExp(
  r'\b(?:SUB\s*TOTAL|(?:NET\s+)?TAXABLE\s*(?:VALUE|AMOUNT|AMT|TOTAL)?|TOTAL GST|GST TOTAL|CGST|SGST|UTGST|IGST)\b',
);
final _currency = RegExp(r'(?:RS\.?|INR|₹)\s*(?=\d)');
final _explicitRate = RegExp(
  r'^\s*[@(]\s*(\d{1,2}(?:\.\d{1,2})?)\s*%?\s*\)?\s*[:=-]?\s*',
);
final _gstSummary = RegExp(r'\b(?:GST\s+SUMMARY|TAX\s+SUMMARY)\b');
final _tableEnd = RegExp(
  r'^(?:NET\s+INVOICE|GRAND\s+TOTAL|ROUND|PAYMENT|DISCOUNT|TOTAL\s+PAYABLE)\b',
);
final _knownSac = RegExp(r'^996331\b\s*');
final _multipleTaxCodes = RegExp(r'^\d{4,8}\s+(?!%)\d');
final _unexpectedTax = RegExp(r'\b(?:IGST|CESS)\b');
final _plainRate = RegExp(r'^\d{1,2}(?:\.\d{1,2})?$');

int? parsePaise(String value) {
  final cleaned = value.trim().replaceFirst(
    RegExp(r'^(?:₹|RS\.?|INR)\s*', caseSensitive: false),
    '',
  );
  if (!_amount.hasMatch(cleaned)) return null;
  final parts = cleaned.replaceAll(',', '').split('.');
  return int.parse(parts.first) * 100 +
      (parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0);
}

DateTime? _date(int year, int month, int day) {
  final candidate = DateTime.utc(year, month, day);
  return candidate.year == year &&
          candidate.month == month &&
          candidate.day == day
      ? candidate
      : null;
}

DateTime? parseInvoiceDate(String text) {
  final match = _iso.firstMatch(text.trim());
  if (match == null) return null;
  return _date(
    int.parse(match[1]!),
    int.parse(match[2]!),
    int.parse(match[3]!),
  );
}

DateTime? _receiptDate(RegExpMatch match) {
  final a = int.parse(match[1]!);
  final b = int.parse(match[2]!);
  final c = int.parse(match[3]!);
  if (match[1]!.length == 4 && match[3]!.length <= 2) return _date(a, b, c);
  final year = match[3]!.length == 2 ? 2000 + c : c;
  // A value over 12 identifies the day. Leave dates like 5/6/2026 for review.
  if (a == b || a > 12) return _date(year, b, a);
  if (b > 12) return _date(year, a, b);
  return null;
}

T? _single<T>(Set<T> values) => values.length == 1 ? values.single : null;

final _totalGstLabel = RegExp(r'^(?:TOTAL GST|GST TOTAL)\s*[:#-]?\s*');

ReceiptTaxDraft readReceiptTax(String text) {
  final dates = <DateTime>{};
  final taxable = <int>{};
  final subtotals = <int>{};
  final central = <int>{};
  final integrated = <int>{};
  final state = <int>{};
  final totals = <int>{};
  final centralRates = <String>{};
  final stateRates = <String>{};
  var utgst = false;
  var sgst = false;
  String? issue;

  for (final pass in text.toUpperCase().split('\f')) {
    final lines = pass
        .split('\n')
        .expand((line) {
          // OCR may merge side-by-side receipt labels into a single row.
          final labels = _summaryLabels.allMatches(line).toList();
          if (line.contains('OUTPUT ') ||
              labels.isEmpty ||
              !RegExp(r'\d').hasMatch(line)) {
            return [line];
          }
          return [
            if (labels.first.start > 0) line.substring(0, labels.first.start),
            for (var i = 0; i < labels.length; i++)
              line.substring(
                labels[i].start,
                i + 1 < labels.length ? labels[i + 1].start : line.length,
              ),
          ];
        })
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    for (final match in _printedDate.allMatches(pass)) {
      final day = _receiptDate(match);
      if (day != null) dates.add(day);
    }

    for (final match in _namedPrintedDate.allMatches(pass)) {
      final name = match[2]!;
      const months = [
        'JAN',
        'FEB',
        'MAR',
        'APR',
        'MAY',
        'JUN',
        'JUL',
        'AUG',
        'SEP',
        'OCT',
        'NOV',
        'DEC',
      ];
      final month = months.indexOf(name.substring(0, 3)) + 1;
      final parsedYear = int.parse(match[3]!);
      final year = match[3]!.length == 2 ? 2000 + parsedYear : parsedYear;
      final day = _date(year, month, int.parse(match[1]!));
      if (month > 0 && day != null) dates.add(day);
    }
    // In wide invoices, the summary may appear beside another table on the
    // same OCR row. Match its explicit labels anywhere on the row.
    for (final match in _beforeTax.allMatches(pass)) {
      final amount = parsePaise(match[1]!);
      if (amount != null) taxable.add(amount);
    }
    final outputCentral = <double, Set<int>>{};
    final outputState = <double, Set<int>>{};
    for (final match in _outputTax.allMatches(pass)) {
      final amount = parsePaise(match[3]!);
      final rate = double.tryParse(match[2]!);
      if (amount == null || rate == null) continue;
      final target = match[1] == 'CGST' ? outputCentral : outputState;
      target.putIfAbsent(rate, () => <int>{}).add(amount);
      utgst = utgst || match[1] == 'UTGST';
      sgst = sgst || match[1] == 'SGST';
    }
    if (outputCentral.isNotEmpty &&
        outputCentral.length == outputState.length &&
        outputCentral.keys.every(outputState.containsKey) &&
        [
          ...outputCentral.values,
          ...outputState.values,
        ].every((v) => v.length == 1)) {
      central.add(outputCentral.values.fold(0, (sum, v) => sum + v.single));
      state.add(outputState.values.fold(0, (sum, v) => sum + v.single));
      if (outputCentral.length > 1) {
        issue = 'Multiple GST rates detected. Review individual items to verify the correct rates.';
      }
    }

    if (_unexpectedTax.hasMatch(pass)) {
      issue = 'This receipt mentions IGST or cess. The restaurant check covers a single CGST and SGST or UTGST summary.';
    }
    for (var index = 0; index < lines.length; index++) {
      var line = lines[index]
          .replaceAll(_currency, '')
          .replaceAll(RegExp(r'\s+%'), '%')
          .replaceAll(RegExp(r'(?<=\d)\s*\.\s*(?=\d)'), '.');
      if (RegExp(r'\bSUB$').hasMatch(line) &&
          index + 1 < lines.length &&
          lines[index + 1].startsWith('TOTAL')) {
        line = 'SUB ${lines[++index].replaceAll(_currency, '')}';
      }
      final label =
          _taxableLabel.firstMatch(line) ?? _totalGstLabel.firstMatch(line);
      final component = _taxLabel.firstMatch(line);
      if (index + 1 < lines.length &&
          (label != null && line.substring(label.end).trim().isEmpty ||
              component != null &&
                  !_tokens
                      .allMatches(
                        line
                            .substring(component.end)
                            .replaceFirst(_explicitRate, ''),
                      )
                      .any((match) => !match[0]!.endsWith('%')))) {
        final next = lines[index + 1]
            .replaceAll(_currency, '')
            .replaceAll(RegExp(r'(?<=\d)\s*\.\s*(?=\d)'), '.');
        if (parsePaise(next) != null) {
          line += ' $next';
          index++;
        }
      }
      final totalLabel = _totalGstLabel.firstMatch(line);
      if (totalLabel != null) {
        final amount = parsePaise(line.substring(totalLabel.end));
        if (amount != null) totals.add(amount);
      }
      final valueLabel = _taxableLabel.firstMatch(line);
      if (valueLabel != null) {
        final amount = parsePaise(line.substring(valueLabel.end));
        if (amount != null) {
          taxable.add(amount);
          if (RegExp(r'^SUB\s*TOTAL').hasMatch(line)) subtotals.add(amount);
        }
      }
      final tax = _taxLabel.firstMatch(line);
      if (tax == null) continue;
      var suffix = line.substring(tax.end);
      final explicitRate = _explicitRate.firstMatch(suffix);
      if (explicitRate != null) {
        suffix = '${explicitRate[1]}% ${suffix.substring(explicitRate.end)}';
      }
      final parts = _tokens
          .allMatches(suffix)
          .map((match) => match[0]!)
          .toList();
      final amounts = parts.where((part) => !part.endsWith('%')).toList();
      final rates = parts.where((part) => part.endsWith('%')).toList();
      if (amounts.length != 1 || rates.length > 1) continue;
      final amount = parsePaise(amounts.single);
      if (amount == null) continue;
      if (tax[1] == 'IGST') {
        integrated.add(amount);
        continue;
      }
      final isCentral = tax[1] == 'CGST';
      (isCentral ? central : state).add(amount);
      if (rates.isNotEmpty) {
        (isCentral ? centralRates : stateRates).add(
          rates.single.replaceAll('%', ''),
        );
      }
      utgst = utgst || tax[1] == 'UTGST';
      sgst = sgst || tax[1] == 'SGST';
    }

    final summaryStart = lines.indexWhere(_gstSummary.hasMatch);
    if (summaryStart < 0) continue;
    final rows = lines
        .skip(summaryStart + 1)
        .takeWhile((line) => !_tableEnd.hasMatch(line))
        .toList();
    final indices = rows.indexed
        .where((entry) => _knownSac.hasMatch(entry.$2))
        .map((entry) => entry.$1)
        .toList();
    if (rows.any(
      (line) => !_knownSac.hasMatch(line) && _multipleTaxCodes.hasMatch(line),
    )) {
      issue = 'The summary appears to include more than one GST category. Check the restaurant line separately.';
    }
    if (indices.length > 1) {
      issue = 'The summary has more than one restaurant tax row. Review the rows separately.';
    }
    if (indices.length != 1 ||
        !rows.any((line) => line.contains('CGST')) ||
        !rows.any((line) => line.contains('SGST') || line.contains('UTGST'))) {
      continue;
    }

    final header = rows.take(indices.single).join(' ');
    if (!header.contains('TAXABLE') ||
        !header.contains('TAX') ||
        !header.contains('RATE')) {
      continue;
    }
    final codeRow = rows[indices.single];
    final values = [
      codeRow.substring(_knownSac.firstMatch(codeRow)!.end),
      ...rows.skip(indices.single + 1).take(2),
    ].join(' ');
    final parts = _tokens.allMatches(values).map((match) => match[0]!).toList();
    if (parts.length != 6) continue;
    final firstRate = parts[0].replaceAll('%', '');
    final secondRate = parts[1].replaceAll('%', '');
    final base = parsePaise(parts[2]);
    final firstTax = parsePaise(parts[3]);
    final secondTax = parsePaise(parts[4]);
    final totalTax = parsePaise(parts[5]);
    if (!_plainRate.hasMatch(firstRate) ||
        !_plainRate.hasMatch(secondRate) ||
        base == null ||
        firstTax == null ||
        secondTax == null ||
        totalTax == null) {
      continue;
    }
    if (firstTax + secondTax != totalTax) {
      issue = 'The printed total GST differs from the sum of its two components. Review the receipt amounts.';
    }
    taxable.add(base);
    central.add(firstTax);
    state.add(secondTax);
    totals.add(totalTax);
    centralRates.add(firstRate);
    stateRates.add(secondRate);
    utgst = utgst || header.contains('UTGST');
    sgst = sgst || header.contains('SGST');
  }

  if (utgst && sgst) {
    issue =
        'The receipt mentions both SGST and UTGST. Review which amounts apply.';
  }
  if ([
    dates,
    taxable,
    central,
    state,
    totals,
    centralRates,
    stateRates,
  ].any((values) => values.length > 1)) {
    issue ??= 'Some readings disagree. Verify the amounts and date against the receipt.';
  }
  final subtotal = _single(subtotals);
  final centralRate = double.tryParse(_single(centralRates) ?? '');
  final stateRate = double.tryParse(_single(stateRates) ?? '');
  if (subtotal != null &&
      centralRate != null &&
      stateRate != null &&
      _single(central) != null &&
      _single(state) != null &&
      (((subtotal * centralRate / 100).round() - _single(central)!).abs() > 1 ||
          ((subtotal * stateRate / 100).round() - _single(state)!).abs() > 1)) {
    issue ??= 'The printed GST amounts do not match the printed rates applied to the full subtotal. Confirm the taxable amount and whether some items use different tax treatment.';
  }
  return ReceiptTaxDraft(
    date: _single(dates),
    taxablePaise: _single(taxable),
    cgstPaise: _single(central),
    stateGstPaise: _single(state),
    igstPaise: _single(integrated),
    totalGstPaise: _single(totals),
    cgstRate: _single(centralRates),
    stateGstRate: _single(stateRates),
    summaryIssue: issue,
    usesUtgst: utgst && !sgst,
  );
}

String formatPaise(int paise) =>
    '₹${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';

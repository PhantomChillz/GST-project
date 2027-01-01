import 'package:flutter_test/flutter_test.dart';
import 'package:gst_check/receipt_tax.dart';

const fixture = '''
TATA STARBUCKS PRIVATE LIMITED
GST NO: 36AAECT0606Q1Z3
Invoice Date:12-31-2026
Short Americano
GST SUMMARY
HSN Code
CGST SGST Taxable Tax
Rate Rate Value Amt
996331
2.50 2.50 570.00
14.25 14.25 28.50
Net Invoice Amount 598.50
Rounded Off Invoice Value 599
''';

RestaurantTaxResult check({
  String date = '2026-12-31',
  RestaurantPremises premises = RestaurantPremises.outsideSpecified,
  int? taxablePaise = 57000,
  int? cgst = 1425,
  int? state = 1425,
  String? cgstRate,
  int? printedTotalPaise,
  bool confirmed = true,
}) => checkRestaurantTax(
  date: parseInvoiceDate(date),
  taxablePaise: taxablePaise,
  cgstPaise: cgst,
  stateGstPaise: state,
  premises: premises,
  singleRestaurantService: confirmed,
  cgstRate: cgstRate,
  printedTotalPaise: printedTotalPaise,
);

void main() {
  test(
    'extracts the photographed receipt’s date, taxable value, split and rates',
    () {
      final receipt = readReceiptTax(fixture);
      expect(receipt.date, DateTime.utc(2026, 12, 31));
      expect(receipt.taxablePaise, 57000);
      expect(receipt.cgstPaise, 1425);
      expect(receipt.stateGstPaise, 1425);
      expect(receipt.totalGstPaise, 2850);
      expect((receipt.cgstRate, receipt.stateGstRate), ('2.50', '2.50'));
      expect(receipt.summaryIssue, isNull);
    },
  );

  test('reads split subtotal and separated tax amounts from receipt OCR', () {
    final receipt = readReceiptTax(
      'Date: 15/08/24\nTotal Qty: 1 Sub\nTotal 290.00\nCGST 2.5 %\n7.25\nSGST 2.5%\n7.25',
    );
    expect(receipt.date, DateTime.utc(2024, 8, 15));
    expect(receipt.taxablePaise, 29000);
    expect(receipt.cgstPaise, 725);
    expect(receipt.stateGstPaise, 725);
  });

  test('reads merged OCR rows, broken decimals and split rate amounts', () {
    final receipt = readReceiptTax(
      'Date: 31-Dec-26\nTotal Qty 1  Sub Total Rs. 2697 CGST @ 2.5% Rs. 63 . 9\n'
      'SGST @ 2.5\nRs. 63.9\nGrand Total Rs. 2825',
    );
    expect(receipt.date, DateTime.utc(2026, 12, 31));
    expect(receipt.taxablePaise, 269700);
    expect(receipt.cgstPaise, 6390);
    expect(receipt.stateGstPaise, 6390);
    expect(receipt.cgstRate, '2.5');
    expect(receipt.stateGstRate, '2.5');
    expect(receipt.summaryIssue, contains('full subtotal'));
  });

  test('extracts a wide multi-rate invoice summary beside other columns', () {
    final tax = readReceiptTax(
      'DATE 2-Sep-25\nPrepared By: PRITAM  AMOUNT BEFORE TAX  61490.82\nTaxable CGST SGST/UTGST Total OUTPUT CGST @ 2.50 % 1040.78\nValue Rate Amount Rate Amount Tax Amount OUTPUT SGST @ 2.50 % 1040.78\nOUTPUT CGST @ 6 % 48.43\nOUTPUT SGST @ 6 % 48.43\nOUTPUT CGST @ 9 % 22.88\nOUTPUT SGST @ 9 % 22.88',
    );
    expect(tax.date, DateTime.utc(2025, 9, 2));
    expect(tax.taxablePaise, 6149082);
    expect(tax.cgstPaise, 111209);
    expect(tax.stateGstPaise, 111209);
    expect(tax.summaryIssue, contains('Multiple GST rates'));
  });

  test('handles labeled amounts, percentages, and ambiguous dates', () {
    final receipt = readReceiptTax(
      'BILL DATE 06/07/2026\nTaxable Amount: ₹1,200.00\nCGST @ 9%: 108.00\nUTGST @ 9%: 108.00',
    );
    expect(receipt.date, isNull);
    expect(receipt.taxablePaise, 120000);
    expect(receipt.cgstPaise, 10800);
    expect(receipt.stateGstPaise, 10800);
    expect(receipt.usesUtgst, true);
  });

  test(
    'does not use contradictory OCR reads or invoice totals as taxable value',
    () {
      final receipt = readReceiptTax(
        'Taxable value 100.00\nCGST: 2.50\fTaxable value 700.00\nTotal 999.00\nCGST: 2.50',
      );
      expect(receipt.taxablePaise, isNull);
      expect(receipt.cgstPaise, 250);
      expect(receipt.summaryIssue, isNotNull);
    },
  );

  test('flags inconsistent tax totals and mentions of IGST', () {
    expect(
      readReceiptTax(fixture.replaceFirst('28.50', '29.50')).summaryIssue,
      contains('differs'),
    );
    expect(
      readReceiptTax('IGST 18.00\nTaxable value 100.00').summaryIssue,
      contains('IGST'),
    );
    final mixed = fixture.replaceFirst(
      'Net Invoice',
      '220299 570.00\nNet Invoice',
    );
    expect(readReceiptTax(mixed).summaryIssue, contains('more than one'));
  });

  test('calculates both restaurant rates and checks the component split', () {
    final outside = check();
    expect(outside.verdict, TaxVerdict.matches);
    expect(outside.expectedRate, 5);
    expect(outside.expectedComponentPaise, 1425);
    expect(outside.chargedPaise, 2850);
    final specified = check(
      premises: RestaurantPremises.specified,
      cgst: 5130,
      state: 5130,
    );
    expect(specified.verdict, TaxVerdict.matches);
    expect(specified.expectedRate, 18);
    expect(check(cgst: 1400, state: 1450).verdict, TaxVerdict.mismatch);
    expect(check(cgst: 5130, state: 5130).verdict, TaxVerdict.mismatch);
    expect(check(cgstRate: '9').verdict, TaxVerdict.mismatch);
    expect(check(printedTotalPaise: 2850).verdict, TaxVerdict.matches);
    expect(check(printedTotalPaise: 2950).verdict, TaxVerdict.mismatch);
  });

  test('uses integer paise, accepts one fraction of rounding and rejects malformed money', () {
    expect(parsePaise('₹1,23,456.7'), 12345670);
    expect(parsePaise('123,4.58'), isNull);
    expect(parsePaise('100.123'), isNull);
    expect(parsePaise('-10'), isNull);
    expect(
      check(taxablePaise: 101, cgst: 2, state: 3).verdict,
      TaxVerdict.matches,
    );
    expect(
      check(taxablePaise: 101, cgst: 2, state: 4).verdict,
      TaxVerdict.mismatch,
    );
  });

  test(
    'asks for review for unclear premises, unsupported dates, or amounts',
    () {
      expect(
        check(premises: RestaurantPremises.unknown).verdict,
        TaxVerdict.needsReview,
      );
      expect(check(confirmed: false).verdict, TaxVerdict.needsReview);
      expect(check(date: '2025-03-31').verdict, TaxVerdict.matches);
      expect(check(date: '2019-09-30').verdict, TaxVerdict.needsReview);
      expect(check(date: '2027-01-01').verdict, TaxVerdict.matches);
      expect(check(date: '2026-02-30').verdict, TaxVerdict.needsReview);
      expect(check(taxablePaise: 0).verdict, TaxVerdict.needsReview);
      expect(check(cgst: null).verdict, TaxVerdict.needsReview);
    },
  );
}

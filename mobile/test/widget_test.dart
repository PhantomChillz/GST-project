import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_check/gstin.dart';
import 'package:gst_check/main.dart';
import 'package:gst_check/receipt_tax.dart';
import 'package:gst_check/receipt_tax_page.dart';
import 'package:gst_check/scan_page.dart';

void main() {
  test('extracts checked GSTINs and orders labeled candidates first', () {
    expect(
      findGstins('Buyer 27AACCN0053F1ZW\nSeller GSTIN: 36 AAECT 0606 Q1Z3'),
      ['36AAECT0606Q1Z3', '27AACCN0053F1ZW'],
    );
    expect(findGstins('GSTIN: 36AAECT0606Q1Z0'), isEmpty);
  });

  test('preserves the actual shortened receipt GSTIN for review', () {
    const raw = 'GSTIN:-33ABJFM149Q1ZJ';
    const vision = 'GSTIN:-33ABJFM149Q1Z)';
    expect(findGstins(raw), isEmpty);
    expect(findGstins(vision), isEmpty);
    expect(findUnverifiedGstins(raw), ['33ABJFM149Q1ZJ']);
    expect(findUnverifiedGstins(vision), ['33ABJFM149Q1Z)']);
    expect(findUnverifiedGstins('FSSAI NO: 12418008003955'), isEmpty);
  });

  test('accepts case, printed separators, and multiple labels without inventing numbers', () {
    const valid = '36AAECT0606Q1Z3';
    expect(findGstins('GST NO.:  \n36-AAECT-0606-Q1Z3'), [valid]);
    expect(findGstins('seller gstin: 36aaect0606q1z3'), [valid]);
    expect(findGstins('GSTIN: 36AAECTO606Q1Z3'), isEmpty);
    expect(findGstins('GSTIN: 36AAECT0606Q1Z'), isEmpty);
    expect(findGstins('prefix X36AAECT0606Q1Z3Y'), isEmpty);
    expect(findGstins('GSTIN: 36AAECT0606Q1Z3\fGSTIN: 36AAECT0606Q1Z3'), [
      valid,
    ]);
    expect(findGstins('CGST 14.25 SGST 14.25 Payment 599'), isEmpty);
  });

  testWidgets('registration screen waits for a receipt', (tester) async {
    await tester.pumpWidget(const GstCheckApp());
    await tester.pumpAndSettle();
    expect(
      find.text('Scan a receipt to check its seller’s GST registration.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Registration is active'), findsNothing);
  });

  test('explains the reported 15-character OCR error and suggests a checked correction', () {
    const read = '36AAOFT5116E125';
    expect(gstinValidationMessage(read), contains('checksum fails'));
    expect(suggestGstins(read), contains('36AAOFT5116E1Z5'));
    expect(findGstins('GSTIN: $read'), isEmpty);
  });

  testWidgets('one receipt supplies both registration and tax review', (
    tester,
  ) async {
    await tester.pumpWidget(const GstCheckApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open camera'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(ScanPage))).pop((
      text: 'GSTIN: 36AAOFT5116E125\nDATE: 2026-12-31\nSUB TOTAL 570.00\nCGST 2.5% 14.25\nSGST 2.5% 14.25',
      gstins: <String>[],
    ));
    await tester.pumpAndSettle();
    expect(find.text('GSTIN needs review'), findsOneWidget);
    await tester.ensureVisible(find.text('Correct GSTIN'));
    await tester.tap(find.text('Correct GSTIN'));
    await tester.pumpAndSettle();
    expect(find.text('36AAOFT5116E1Z5'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('GST read: ₹28.50'), findsOneWidget);
    final entry = find.text('Review tax on this bill');
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food at a restaurant or takeaway'));
    await tester.pumpAndSettle();
    expect(find.text('Restaurant and takeaway receipts'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('570.00'),
      250,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('570.00'), findsOneWidget);
  });

  testWidgets('checks the receipt fields reused from OCR', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ReceiptTaxPage(
          receiptText:
              'Invoice date: 2026-12-31\nTaxable value: 570.00\n'
              'CGST @ 2.50%: 14.25\nSGST @ 2.50%: 14.25\nTotal GST: 28.50',
        ),
      ),
    );
    final scrollable = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    final dropdown = find.byType(DropdownButton<RestaurantPremises>);
    await tester.scrollUntilVisible(dropdown, 250, scrollable: scrollable);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('No — regular restaurant or café').last);
    await tester.pumpAndSettle();
    final confirmation = find.byType(CheckboxListTile);
    await tester.scrollUntilVisible(confirmation, 150, scrollable: scrollable);
    final check = find.text('Check tax');
    await tester.scrollUntilVisible(check, 150, scrollable: scrollable);
    await tester.tap(check);
    await tester.pumpAndSettle();
    expect(find.text('GST amounts match'), findsOneWidget);
    expect(find.text('Sum of tax components · ₹28.50'), findsOneWidget);
  });
}

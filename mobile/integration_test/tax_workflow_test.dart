import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_check/invoice_tax.dart';
import 'package:gst_check/invoice_tax_page.dart';
import 'package:gst_check/ocr.dart';
import 'package:gst_check/receipt_tax.dart';
import 'package:gst_check/receipt_tax_page.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const directory = String.fromEnvironment('TAX_FIXTURES');
  const grocery = String.fromEnvironment('TAX_GROCERY_FIXTURE');

  testWidgets('restaurant image fills actual visible tax fields', (
    tester,
  ) async {
    final text = await readPhoto(XFile('$directory/01-starbucks-demo.png'));
    // The demo has only a merchant name and percentages; the classifier must not guess from the rate.
    expect(isRestaurantReceipt(text), isFalse, reason: text);
    await tester.pumpWidget(
      MaterialApp(home: InvoiceTaxPage(receiptText: text)),
    );
    await tester.pumpAndSettle();
    final alternative = find.text('This is a restaurant bill');
    await tester.ensureVisible(alternative);
    await tester.tap(alternative);
    await tester.pumpAndSettle();
    expect(find.byType(ReceiptTaxPage), findsOneWidget);
    expect(find.text('Amount before GST · ₹570.00'), findsOneWidget);
    expect(find.textContaining('CGST charged · ₹14.25'), findsOneWidget);
    expect(find.textContaining('SGST charged · ₹14.25'), findsOneWidget);
    expect(find.text('Sum of tax components · ₹28.50'), findsOneWidget);
    final scrollable = find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first;
    for (final label in [
      'Invoice date',
      'Amount before GST',
      'CGST charged',
      'SGST or UTGST charged',
    ]) {
      final field = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == label,
      );
      await tester.scrollUntilVisible(field, 180, scrollable: scrollable);
      final controller = tester.widget<TextField>(field).controller!;
      final expected = switch (label) {
        'Invoice date' => '2026-12-31',
        'Amount before GST' => '570.00',
        _ => '14.25',
      };
      expect(controller.text, expected);
    }
  }, skip: directory.isEmpty);

  for (final sample in [
    (name: '02-mixed-gst-demo.png', items: ['Laptop', 'Milk'], total: '180.00'),
    (name: '03-hotel-demo.png', items: ['Room'], total: '375.00'),
  ]) {
    testWidgets('${sample.name} fills the invoice fields', (tester) async {
      final text = await readPhoto(XFile('$directory/${sample.name}'));
      expect(isRestaurantReceipt(text), isFalse, reason: text);
      final bill = readInvoice(text);
      expect(
        bill.lines.map((line) => line.description),
        sample.items,
        reason: text,
      );
      await tester.pumpWidget(
        MaterialApp(home: InvoiceTaxPage(receiptText: text)),
      );
      await tester.pumpAndSettle();
      final scrollable = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      final total = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Total GST (₹)',
      );
      await tester.scrollUntilVisible(total, 180, scrollable: scrollable);
      expect(tester.widget<TextField>(total).controller!.text, sample.total);
      for (final item in sample.items) {
        await tester.scrollUntilVisible(
          find.text(item),
          180,
          scrollable: scrollable,
        );
        expect(find.text(item), findsOneWidget);
      }
    }, skip: directory.isEmpty);
  }

  testWidgets('real grocery receipt carries summary into the invoice screen', (
    tester,
  ) async {
    final text = await readPhoto(XFile(grocery));
    final summary = readReceiptTax(text);
    expect(summary.taxablePaise, 6149082, reason: text);
    expect(summary.cgstPaise, 111209, reason: text);
    expect(summary.stateGstPaise, 111209, reason: text);
    expect(isRestaurantReceipt(text), isFalse);
    await tester.pumpWidget(
      MaterialApp(home: InvoiceTaxPage(receiptText: text)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Before GST · ₹61490.82'), findsOneWidget);
    expect(find.text('CGST · ₹1112.09'), findsOneWidget);
    expect(find.text('SGST · ₹1112.09'), findsOneWidget);
  }, skip: grocery.isEmpty);
}

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gst_check/invoice_tax.dart';
import 'package:gst_check/gstin.dart';
import 'package:gst_check/paddle_ocr.dart';
import 'package:gst_check/receipt_tax.dart';
import 'package:image/image.dart' as im;
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const path = String.fromEnvironment('OCR_BILL_FIXTURE');
  testWidgets(
    'primary PaddleOCR extracts registration and every tax field from the same picture',
    (_) async {
      final image = im.decodeImage(await File(path).readAsBytes())!;
      final text = await PaddleOcr.instance.recognize(image);
      final tax = readReceiptTax(text);
      expect(findGstins(text), contains('36AAECT0606Q1Z3'), reason: text);
      expect(tax.date, DateTime.utc(2026, 12, 31), reason: text);
      expect(tax.taxablePaise, 57000, reason: text);
      expect(tax.cgstPaise, 1425, reason: text);
      expect(tax.stateGstPaise, 1425, reason: text);
      expect(tax.totalGstPaise, 2850, reason: text);
    },
    skip: path.isEmpty,
  );
  const realPath = String.fromEnvironment('OCR_REAL_BILL_FIXTURE');
  testWidgets('primary OCR on a multi-rate grocery invoice', (_) async {
    final image = im.decodeImage(await File(realPath).readAsBytes())!;
    final text = await PaddleOcr.instance.recognize(image);
    final tax = readReceiptTax(text);
    final invoice = readInvoice(text);
    debugPrint(
      'Primary real invoice: date=${tax.date}, taxable=${tax.taxablePaise}, CGST=${tax.cgstPaise}, SGST=${tax.stateGstPaise}, printed total GST=${tax.totalGstPaise}, items=${invoice.lines.length}',
    );
    for (final line
        in text
            .split('\n')
            .where(
              (line) => RegExp(
                r'AMOUNT BEFORE TAX|OUTPUT CGST|OUTPUT SGST|TAXABLE|GST SUMMARY|TOTAL GST|RATE.*QUANTITY|\\bDATE\\b',
                caseSensitive: false,
              ).hasMatch(line),
            )) {
      debugPrint(line);
    }
    for (final item in invoice.lines) {
      debugPrint(
        'Matched item: ${item.description}, ${item.code}, ${item.value}, ${item.charged}',
      );
    }
    expect(findGstins(text), contains('19AAPCS8731C1Z0'));
    expect(tax.date, DateTime.utc(2025, 9, 2));
    expect(tax.taxablePaise, 6149082);
    expect(tax.cgstPaise, 111209);
    expect(tax.stateGstPaise, 111209);
    expect(tax.summaryIssue, contains('Multiple GST rates'));
  }, skip: realPath.isEmpty);
}

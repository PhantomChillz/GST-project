import 'gstin.dart';
import 'receipt_tax.dart';
import 'invoice_tax.dart';

bool isReadableReceiptText(String text) =>
    findGstins(text).isNotEmpty || hasTaxDetails(text);

bool hasTaxDetails(String text) {
  final tax = readReceiptTax(text);
  return tax.taxablePaise != null &&
      tax.cgstPaise != null &&
      tax.stateGstPaise != null;
}

/// A registration match alone cannot establish that a receipt was fully read.
bool hasCompleteTaxDetails(String text) {
  final tax = readReceiptTax(text);
  return tax.date != null &&
      tax.taxablePaise != null &&
      tax.cgstPaise != null &&
      tax.stateGstPaise != null &&
      tax.cgstRate != null &&
      tax.stateGstRate != null;
}

/// Retain an independent OCR pass when it supplies a missing bill field.
/// Downstream parsers compare passes and leave disagreements for review.
bool addsBillDetails(String first, String second) {
  final a = readReceiptTax(first), b = readReceiptTax(second);
  final before = [
    a.date,
    a.taxablePaise,
    a.cgstPaise,
    a.stateGstPaise,
    a.totalGstPaise,
    a.cgstRate,
    a.stateGstRate,
  ];
  final after = [
    b.date,
    b.taxablePaise,
    b.cgstPaise,
    b.stateGstPaise,
    b.totalGstPaise,
    b.cgstRate,
    b.stateGstRate,
  ];
  for (var i = 0; i < before.length; i++) {
    if (before[i] == null && after[i] != null) return true;
  }
  return readInvoice(first).lines.isEmpty &&
      readInvoice(second).lines.isNotEmpty;
}

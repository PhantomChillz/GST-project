import 'package:flutter_test/flutter_test.dart';
import 'package:gst_check/gstin.dart';
import 'package:gst_check/invoice_tax.dart';
import 'package:gst_check/receipt_tax.dart';

// Transcribed from the user's original photo; this checks parsing, not OCR.
const text = '''THE JOINT AL MANDI
Date: 31-Dec-26 10:05 PM
Bill Number: 12437255
Name Qty Amount
---------------------------------
Chicken Fry Mandi (Full) 1 Rs.729
Chicken Al Faham Mandi 1 Rs.729
(Full)
Chicken Jucy Mandi 1 Rs.1099
(Jumbo)
Softdrink Small 7 Rs.140
---------------------------------
Sub Total: Rs. 2697
CGST @ 2.5%: Rs. 63.9
SGST @ 2.5%: Rs. 63.9
GRAND TOTAL: Rs. 2825
GSTIN: 36AAOFT5116E1Z5
State: Telangana''';

void main() {
  test('Joint Al Mandi receipt extracts printed GSTIN, date and amounts', () {
    expect(findGstins(text), ['36AAOFT5116E1Z5']);
    final draft = readReceiptTax(text);
    expect(draft.date, DateTime.utc(2026, 12, 31));
    expect(draft.taxablePaise, 269700);
    expect(draft.cgstPaise, 6390);
    expect(draft.stateGstPaise, 6390);
    expect(draft.cgstRate, '2.5');
    expect(draft.stateGstRate, '2.5');
    expect(draft.summaryIssue, contains('full subtotal'));
  });
  test('explains the likely food-only calculation even if OCR reads 2.58%', () {
    final invoice = readInvoice(text.replaceAll('2.5%', '2.58%'));
    final result = assessRestaurantBill(invoice.summary, invoice.lines);
    expect(result.title, 'GST appears to cover the food');
    expect(result.chargedPaise, 12780);
    expect(result.explanation, contains('₹2557.00'));
    expect(result.explanation, contains('₹140.00'));
    final withoutItems = assessRestaurantBill(invoice.summary, []);
    expect(withoutItems.title, 'The bill leaves the GST unexplained');
  });
  test('Joint Al Mandi item table reads printed names, quantities and line amounts', () {
    final draft = readInvoice(text);
    expect(draft.lines.map((line) => line.description), [
      'Chicken Fry Mandi (Full)',
      'Chicken Al Faham Mandi (Full)',
      'Chicken Jucy Mandi (Jumbo)',
      'Softdrink Small',
    ]);
    expect(draft.lines.map((line) => line.quantity), ['1', '1', '1', '7']);
    expect(draft.lines.map((line) => line.value), [
      72900,
      72900,
      109900,
      14000,
    ]);
    expect(
      draft.lines.every((line) => line.code.isEmpty && line.charged == null),
      isTrue,
    );
    expect(draft.lines.fold<int>(0, (sum, line) => sum + line.value!), 269700);
  });
}

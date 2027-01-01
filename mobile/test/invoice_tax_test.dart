import 'package:flutter_test/flutter_test.dart';
import 'package:gst_check/invoice_tax.dart';
import 'package:gst_check/receipt_tax.dart';

void main() {
  test(
    'wide tables with different column semantics are not misread as tax rows',
    () {
      final draft = readInvoice(
        'HSN/SAC RATE QUANTITY PER RATE GST DISCOUNT DISCOUNT\n10 MOONG DAL BIG 30 KG BAG 07133190 419.05 5% 838.10\nAMOUNT BEFORE TAX 61490.82',
      );
      expect(draft.lines, isEmpty);
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'reference rates show the arithmetic without validating classification',
    () {
      const split = InvoiceSplit.interState;
      final rule = referenceRateRule(
        rate: '18',
        source: 'https://egazette.gov.in/WriteReadData/2025/266211.pdf',
        split: split,
      );
      final result = checkInvoiceLine(
        const InvoiceLine(code: '8471', value: 100000, charged: 18000),
        rule,
        split,
      );
      expect(result.expected, 18000);
      expect(result.verdict, TaxVerdict.needsReview);
      expect(
        referenceRateRule(
          rate: '18',
          source: 'https://egazette.gov.in.example.org',
          split: split,
        ),
        isNull,
      );
    },
  );

  test(
    'hotel, salon, laundry and telecom rules use the supply details',
    () async {
      final catalog = await GstCatalog.load();
      final date = DateTime.utc(2026, 12, 31);
      const intra = InvoiceSplit.intraState;
      const inter = InvoiceSplit.interState;
      expect(catalog.rulesFor('996311', date, intra), isEmpty);
      expect(
        catalog
            .rulesFor('996311', date, intra, roomValuePerDay: 750000)
            .single
            .rate,
        500,
      );
      expect(
        catalog
            .rulesFor('996311', date, inter, roomValuePerDay: 750001)
            .single
            .rate,
        1800,
      );
      expect(catalog.rulesFor('999721', date, intra).single.rate, 500);
      expect(catalog.rulesFor('999712', date, intra).single.rate, 1800);
      expect(catalog.rulesFor('998413', date, inter).single.rate, 1800);
      expect(
        catalog.rulesFor('999721', DateTime.utc(2025, 9, 21), intra),
        isEmpty,
      );
      expect(catalog.rulesFor('999721', DateTime.utc(2027), intra), isEmpty);
    },
  );

  test(
    'flags a positive compensation cess when a verified nil rule applies',
    () async {
      final catalog = await GstCatalog.load();
      final rule = catalog
          .rulesFor('8471', DateTime.utc(2026, 11, 5), InvoiceSplit.interState)
          .firstWhere((rule) => rule.id.contains('456'));
      const charged = InvoiceLine(
        code: '8471',
        value: 100000,
        charged: 18000,
        cess: 1000,
      );
      final result = checkInvoiceLine(charged, rule, InvoiceSplit.interState);
      expect(result.verdict, TaxVerdict.mismatch);
      expect(result.detail, contains('Compensation Cess is nil'));
      expect(rule.compensationCessSource, isNotNull);
    },
  );

  test(
    'extracts different rates and retains repeated items once per OCR pass',
    () {
      const text =
          'Invoice date 2026-10-31\nLaptop 8471 1000.00 18% 180.00\n'
          'Laptop 8471 1000.00 18% 180.00\nWhole milk 0401 50.00 0% 0.00\n'
          'Total GST: 360.00';
      final bill = readInvoice('$text\f$text');
      expect(bill.lines.map((line) => line.printedRate), [1800, 1800, 0]);
      expect(bill.date, DateTime.utc(2026, 10, 31));
      expect(bill.printedGst, 36000);
      expect(
        readInvoice('$text\f${text.replaceFirst('180.00', '188.00')}').lines,
        isEmpty,
      );
    },
  );

  test('reads multiline receipt items without inventing line taxes', () {
    final bill = readInvoice(
      'HSN Code Qty Price Disc Amt\n'
      'Short Americano\n996331 1 285.00 0.00 285.00\n'
      'Short Americano\n996331 1 285.00 0.00 285.00\nTotal 570.00',
    );
    expect(bill.lines.length, 2);
    expect(bill.lines.first.code, '996331');
    expect(bill.lines.first.value, 28500);
    expect(bill.lines.first.charged, isNull);
  });

  test(
    'catalog searches by heading and service description with dated rules',
    () async {
      final catalog = await GstCatalog.load();
      expect(catalog.search('8471').first.code, '8471');
      expect(
        catalog
            .search('information technology consulting')
            .any((item) => item.code == '998313'),
        isTrue,
      );
      expect(
        catalog
            .rulesFor(
              '8471',
              DateTime.utc(2026, 11, 5),
              InvoiceSplit.interState,
            )
            .any((rule) => rule.rate == 1800),
        isTrue,
      );
      expect(
        catalog.rulesFor(
          '8471',
          DateTime.utc(2026, 11, 6),
          InvoiceSplit.interState,
        ),
        isEmpty,
      );
      expect(
        catalog
            .rulesFor(
              '4012',
              DateTime.utc(2026, 10, 31),
              InvoiceSplit.intraState,
            )
            .where((rule) => rule.id.contains('272A')),
        isEmpty,
      );
      expect(
        catalog
            .rulesFor(
              '4012',
              DateTime.utc(2026, 11, 1),
              InvoiceSplit.intraState,
            )
            .any((rule) => rule.rate == 500 && rule.id.contains('272A')),
        isTrue,
      );
    },
  );

  test(
    'checks inclusive prices, optional printed rates and explicit components',
    () {
      const rate = GstRule(
        'test',
        'test',
        1800,
        '',
        centralRate: 900,
        stateRate: 900,
      );
      const inclusive = InvoiceLine(
        value: 11800,
        charged: 1800,
        includesTax: true,
        integrated: 1800,
      );
      expect(
        checkInvoiceLine(inclusive, rate, InvoiceSplit.interState).expected,
        1800,
      );
      expect(
        checkInvoiceLine(inclusive, rate, InvoiceSplit.interState).verdict,
        TaxVerdict.matches,
      );
      const incorrect = InvoiceLine(
        value: 10000,
        charged: 1800,
        central: 800,
        state: 1000,
      );
      expect(
        checkInvoiceLine(incorrect, rate, InvoiceSplit.intraState).verdict,
        TaxVerdict.mismatch,
      );
      const cess = InvoiceLine(value: 10000, charged: 1800, cess: 100);
      expect(
        checkInvoiceLine(cess, rate, InvoiceSplit.intraState).verdict,
        TaxVerdict.needsReview,
      );
      expect(
        checkInvoiceLine(inclusive, null, InvoiceSplit.interState).verdict,
        TaxVerdict.needsReview,
      );
    },
  );
}

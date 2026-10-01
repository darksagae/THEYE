import 'package:flutter_test/flutter_test.dart';

import 'package:produce_system/models/models.dart';

void main() {
  // JUDE YELLOW, copied cell for cell from the yard's own Excel sheet.
  final jude = PoeTotals(
    [
      145, 115, 156, 154, 123, //
      134, 133, 129, 178, 134, //
      142, 156, 154, 137, 167, //
    ],
    pricePerKg: 2900,
    laborPerBag: 1500,
  );

  test('column totals match the underlined row, empty columns are 0', () {
    expect(jude.columnTotals(6), [693, 708, 756, 0, 0, 0]);
  });

  test('summary matches the sheet', () {
    expect(jude.total, 2157);
    expect(jude.bags, 15);
    expect(jude.labor, 22500);
    expect(jude.totalCash, 6255300);
    expect(jude.net, 6232800);
  });

  test('a cleared cell is 0 and stops counting as a bag', () {
    final t = PoeTotals([145, 0, 156], pricePerKg: 2900, laborPerBag: 1500);
    expect(t.bags, 2);
    expect(t.total, 301);
    expect(t.columnTotals(1), [301]);
  });

  test('a loan comes out of the net; a short delivery settles what it can',
      () {
    expect(jude.settleable(2000000), 2000000);
    final withLoan = PoeTotals(jude.cells,
        pricePerKg: 2900, laborPerBag: 1500, loan: 2000000);
    expect(withLoan.net, 4232800);
    // Goods worth 6,232,800 after labour cannot settle a 7,000,000 loan.
    expect(jude.settleable(7000000), 6232800);
    expect(jude.settleable(0), 0);
  });

  test('the sheet name finds its loan holder', () {
    const holders = ['JUDE', 'JUDE K', 'MUHINDO'];
    expect(matchTrader('JUDE YELLOW', holders), 'JUDE');
    expect(matchTrader('jude k maize', holders), 'JUDE K');
    expect(matchTrader('Muhindo', holders), 'MUHINDO');
    expect(matchTrader('JUDEX BEANS', holders), isNull);
    expect(matchTrader('KABUGHO', holders), isNull);
  });
}

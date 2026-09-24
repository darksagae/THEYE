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
}

import 'package:flutter_test/flutter_test.dart';

import 'package:supermarket_pos/services/accounting_export.dart';
import 'package:supermarket_pos/services/csv_codec.dart';

void main() {
  test('formatted money uses grouping and is quoted as one CSV field', () {
    expect(AccountingExport.formatMoney(1234.5), '1,234.50');
    expect(
      AccountingExport.encodeRow([
        'cash',
        AccountingExport.formatMoney(1234.5),
      ]),
      'cash,"1,234.50"',
    );
  });

  test('CSV encoding escapes quotes and line breaks', () {
    expect(
      AccountingExport.encodeRow(['Milk, fresh', '5" pack', 'line\nbreak']),
      '"Milk, fresh","5"" pack","line\nbreak"',
    );
  });

  test('encoded money survives a parser round trip as one field', () {
    final encoded = AccountingExport.encodeRow([
      'Inventory',
      AccountingExport.formatMoney(1234567.89),
      'memo with "quotes"',
    ]);
    expect(encoded, 'Inventory,"1,234,567.89","memo with ""quotes"""');
    expect(CsvCodec.decodeRow(encoded), [
      'Inventory',
      '1,234,567.89',
      'memo with "quotes"',
    ]);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:pharma_pos/services/drug_catalog.dart';

/// Run with a throwaway HOME:  HOME=$(mktemp -d) flutter test test/catalog_import_test.dart
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  test('the full THEYE drug catalogue CSV imports and is searchable', () async {
    await DrugCatalog.clear();
    // Relative to the package root, where `flutter test` runs.
    final result =
        await DrugCatalog.importCsv('data/theyedrugcatalog.csv');
    // ignore: avoid_print
    print('imported=${result.imported} skipped=${result.skipped} '
        'error=${result.error}');
    expect(result.ok, isTrue);
    expect(result.imported, greaterThan(3000));

    final total = await DrugCatalog.count();
    // ignore: avoid_print
    print('catalogue count=$total');

    final para = await DrugCatalog.search('paracetamol', limit: 100);
    // ignore: avoid_print
    print('paracetamol matches=${para.length}');
    expect(para.length, greaterThan(3));

    final amox = await DrugCatalog.search('amox', limit: 100);
    // ignore: avoid_print
    print('amox matches=${amox.length}');
    expect(amox.length, greaterThan(3));
  });
}

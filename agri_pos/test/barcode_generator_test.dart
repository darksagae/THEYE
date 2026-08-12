import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:agri_pos/config/theye_storage.dart';
import 'package:agri_pos/db/pos_database.dart';
import 'package:agri_pos/models/models.dart';
import 'package:agri_pos/services/barcode_generator.dart';
import 'package:agri_pos/services/inventory_transactions.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUpAll(() async {
    final tmp = await Directory.systemTemp.createTemp('agri_barcode');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);
    TheyeStorage.overrideRootForTesting(tmp);
  });

  setUp(() async {
    final d = await PosDatabase.instance.db;
    await d.delete('sale_item_lots');
    await d.delete('sale_items');
    await d.delete('product_changes');
    await d.delete('stock_moves');
    await d.delete('inventory_lots');
    await d.delete('products');
  });

  test('ean13 builds a 13-digit code with a valid check digit', () {
    expect(BarcodeGenerator.ean13(1), '2902608000018');
    expect(BarcodeGenerator.ean13(9001), '2902608090019');
    expect(BarcodeGenerator.ean13(99999), '2902608999992');
    for (final serial in [1, 42, 9001, 199, 99999]) {
      final code = BarcodeGenerator.ean13(serial);
      expect(code, matches(RegExp(r'^\d{13}$')));
      expect(code.startsWith(BarcodeGenerator.prefix), isTrue);
      var sum = 0;
      for (var i = 0; i < 12; i++) {
        sum += int.parse(code[i]) * (i.isEven ? 1 : 3);
      }
      expect(int.parse(code[12]), (10 - sum % 10) % 10);
    }
  });

  test('ensure keeps a supplied barcode', () async {
    final d = await PosDatabase.instance.db;
    expect(await BarcodeGenerator.ensure(d, ' 6009800100015 '), '6009800100015');
  });

  test('addProduct assigns a unique internal barcode when missing', () async {
    final id1 = await InventoryTransactions.addProduct(
      product: Product(
        name: 'Hoe head',
        buyingCost: 5000,
        limitPrice: 7000,
        retailPrice: 9000,
      ),
      operator: 'tester',
    );
    final id2 = await InventoryTransactions.addProduct(
      product: Product(
        name: 'Panga 21 inch',
        buyingCost: 8000,
        limitPrice: 10000,
        retailPrice: 12000,
      ),
      operator: 'tester',
    );
    final d = await PosDatabase.instance.db;
    final a = (await d.query('products', where: 'id = ?', whereArgs: [id1]))
        .single;
    final b = (await d.query('products', where: 'id = ?', whereArgs: [id2]))
        .single;
    expect(a['barcode'], '2902608000018');
    expect(b['barcode'], '2902608000025');
    expect(a['barcode'], isNot(b['barcode']));
  });

  test('nextAvailable skips serials already taken', () async {
    final d = await PosDatabase.instance.db;
    await InventoryTransactions.addProduct(
      product: Product(
        name: 'Taken',
        buyingCost: 1,
        limitPrice: 1,
        retailPrice: 1,
        barcode: BarcodeGenerator.ean13(1),
      ),
      operator: 'tester',
    );
    expect(await BarcodeGenerator.nextAvailable(d), BarcodeGenerator.ean13(2));
  });
}

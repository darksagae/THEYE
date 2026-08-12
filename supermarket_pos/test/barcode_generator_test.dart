import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:supermarket_pos/config/theye_storage.dart';
import 'package:supermarket_pos/db/pos_database.dart';
import 'package:supermarket_pos/services/barcode_generator.dart';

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
    final tmp = await Directory.systemTemp.createTemp('super_barcode');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);
    TheyeStorage.overrideRootForTesting(tmp);
  });

  setUp(() async {
    final d = await PosDatabase.instance.db;
    await d.delete('sale_items');
    await d.delete('stock_moves');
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
    expect(
      await BarcodeGenerator.ensure(d, ' 6009800100015 '),
      '6009800100015',
    );
  });

  test('nextAvailable skips serials already taken', () async {
    final d = await PosDatabase.instance.db;
    await d.insert('products', {
      'name': 'Taken',
      'category': '',
      'unit': '',
      'retail_price': 1,
      'limit_price': 1,
      'buying_cost': 1,
      'stock_count': 0,
      'low_stock_threshold': 5,
      'barcode': BarcodeGenerator.ean13(1),
      'active': 1,
      'created_at': DateTime.now().toIso8601String(),
    });
    expect(await BarcodeGenerator.nextAvailable(d), BarcodeGenerator.ean13(2));
  });
}

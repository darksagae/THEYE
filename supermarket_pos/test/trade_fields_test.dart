import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:supermarket_pos/config/theye_storage.dart';
import 'package:supermarket_pos/db/pos_database.dart';
import 'package:supermarket_pos/models/models.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

/// The columns a boutique and a pharmacy need, and the migration that gives
/// them to a shop that is already trading.
///
/// The trade profile promises that a boutique gets size and colour and a
/// pharmacy gets a batch number. A flag nothing stores is a promise the
/// product does not keep, so these check the columns are really there, really
/// round-trip, and really arrive on a v4 database rather than only on a fresh
/// install -- which is the case nobody has, since every existing shop is v4.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('smkt_trade');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);
    TheyeStorage.overrideRootForTesting(tmp);
  });

  Future<Set<String>> productColumns() async {
    final rows = await (await PosDatabase.instance.db).rawQuery(
      'PRAGMA table_info("products")',
    );
    return {for (final r in rows) r['name'] as String};
  }

  test('a fresh install has the boutique and pharmacy columns', () async {
    expect(await productColumns(), containsAll(['size', 'colour', 'batch_no']));
  });

  test('they round-trip through the model', () async {
    final d = await PosDatabase.instance.db;
    final id = await d.insert(
      'products',
      Product(
        name: 'Kitenge dress',
        buyingCost: 30000,
        limitPrice: 45000,
        retailPrice: 60000,
        size: 'M',
        colour: 'Indigo',
        batchNo: 'B-2291',
      ).toRow()..['created_at'] = DateTime.now().toIso8601String(),
    );
    final back = Product.fromRow(
      (await d.query('products', where: 'id = ?', whereArgs: [id])).single,
    );
    expect(back.size, 'M');
    expect(back.colour, 'Indigo');
    expect(back.batchNo, 'B-2291');
  });

  test('a product saved without them reads back blank, not null', () async {
    final d = await PosDatabase.instance.db;
    final id = await d.insert(
      'products',
      Product(
        name: 'Cement 50kg',
        buyingCost: 32000,
        limitPrice: 35000,
        retailPrice: 38000,
      ).toRow()..['created_at'] = DateTime.now().toIso8601String(),
    );
    final back = Product.fromRow(
      (await d.query('products', where: 'id = ?', whereArgs: [id])).single,
    );
    expect(back.size, '');
    expect(back.colour, '');
    expect(back.batchNo, '');
  });

  test('a shop already trading on v4 gets them, keeping its stock', () async {
    // The real case: nobody installs fresh. Build a v4 database by hand,
    // put a row in it, then let the product open it and migrate.
    final path = '${tmp.path}/v4_shop.db';
    final v4 = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(version: 4),
    );
    await v4.execute('''
      CREATE TABLE products(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT '',
        unit TEXT NOT NULL DEFAULT '',
        buying_cost REAL NOT NULL,
        limit_price REAL NOT NULL,
        retail_price REAL NOT NULL,
        stock_count REAL NOT NULL DEFAULT 0,
        low_stock_threshold REAL NOT NULL DEFAULT 5,
        expiry_date TEXT,
        barcode TEXT,
        tag TEXT NOT NULL DEFAULT '',
        image_path TEXT,
        active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )''');
    await v4.insert('products', {
      'name': 'Roofing nails 3in',
      'buying_cost': 8000.0,
      'limit_price': 9000.0,
      'retail_price': 10000.0,
      'stock_count': 12.0,
      'created_at': DateTime.now().toIso8601String(),
    });
    await v4.close();

    final migrated = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 5,
        onUpgrade: (d, from, to) =>
            PosDatabase.instance.upgradeForTesting(d, from, to),
      ),
    );
    final columns = {
      for (final r in await migrated.rawQuery('PRAGMA table_info("products")'))
        r['name'] as String,
    };
    expect(columns, containsAll(['size', 'colour', 'batch_no']));

    final row = (await migrated.query(
      'products',
      where: "name = 'Roofing nails 3in'",
    )).single;
    expect(row['stock_count'], 12.0, reason: 'the migration lost the stock');
    expect(row['size'], '', reason: 'existing rows must not read back null');
    await migrated.close();
  });
}

// Demo data for Supermarket POS. Run with: flutter test tool/seed_demo.dart
//
// A developer seed script, not shipped code: printing is how it reports.
//
// Why this exists: a screenshot of an empty screen teaches nobody anything,
// and walking the setup wizard by hand thirteen times to take one is worse.
// A seeder fills the company profile and sets setupComplete, so the app opens
// at the login screen with a shop's worth of data behind it.
// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// `show`, because this till has its own PosConfig and Product; a bare
// import of the shared package makes them ambiguous.
import 'package:theye_pos/theye_pos.dart' show PhotoStore;
import 'package:supermarket_pos/config/pos_config.dart';
import 'package:supermarket_pos/config/theye_storage.dart';
import 'package:supermarket_pos/db/pos_database.dart';
import 'package:supermarket_pos/models/models.dart';
import 'package:supermarket_pos/services/ledger.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  // The folder the app itself uses for product pictures; see main.dart.
  PhotoStore.configureDirectory(TheyeStorage.photos);

  test('seed a stocked supermarket', () async {
    final p = PosConfig.instance.profile;
    p.companyName = 'Kabalagala Mini Market';
    p.tagline = 'Open till late';
    p.addressLine = 'Ggaba Road, Kabalagala, Kampala';
    p.phone1 = '+256 700 336 921';
    p.email = 'till@kabalagalamini.ug';
    p.taxEnabled = true;
    p.tin = '1003114522';
    p.vatRate = 18;
    p.currency = 'UGX';
    p.receiptFooter = 'Thank you. Please keep your receipt for exchanges.';
    p.setupComplete = true;
    // The config method only copies the file and hands back where it landed;
    // it does not touch the profile itself, so the caller is the one that
    // has to record the path before saving.
    p.loginImagePath = await PosConfig.instance.importLoginImage(
      '../docs/demo_photos/supermarket_pos/login.jpg',
    );
    await PosConfig.instance.save();

    final db = PosDatabase.instance;
    final d = await db.db;

    // The catalogue. Buying cost as well as retail, because the books cannot
    // report a gross margin without it and an empty margin column on the
    // Reports screen looks like a bug.
    // `unit` matters here: rice goes by the kilo and soap by the bar, and a
    // receipt that says "1 rice" reads as a mistake.
    final products = <(String, String, String, double, double, double)>[
      ('Rice, Super Kaiso, 1kg', 'Dry goods', 'kg', 5200, 4300, 180),
      ('Posho, maize flour, 2kg', 'Dry goods', 'pkt', 7000, 5600, 120),
      ('Sugar, Kakira, 1kg', 'Dry goods', 'kg', 5500, 4700, 140),
      ('Cooking oil, 1L', 'Dry goods', 'btl', 9500, 7900, 96),
      ('Beans, Nambale, 1kg', 'Dry goods', 'kg', 4800, 3900, 88),
      ('Bread, 600g loaf', 'Bakery', 'loaf', 5000, 3800, 24),
      ('Milk, 500ml', 'Dairy', 'pkt', 2200, 1700, 60),
      ('Eggs, tray of 30', 'Dairy', 'tray', 15000, 12500, 18),
      ('Soda, 500ml', 'Drinks', 'btl', 2500, 1900, 240),
      ('Bottled water, 1.5L', 'Drinks', 'btl', 2000, 1400, 156),
      ('Bar soap, 1kg', 'Household', 'bar', 6500, 5200, 72),
      ('Washing powder, 500g', 'Household', 'pkt', 8000, 6400, 54),
      ('Toilet paper, 4 rolls', 'Household', 'pack', 6000, 4600, 66),
      ('Matchbox', 'Household', 'pc', 500, 300, 200),
      // Deliberately below its threshold, so the low-stock warning has
      // something to warn about.
      ('Salt, iodised, 1kg', 'Dry goods', 'kg', 2000, 1500, 3),
    ];

    // This product has no InventoryTransactions service — its Inventory screen
    // writes the row itself — so the seeder does the same two writes that
    // screen does: the product, and the stock_moves line recording where the
    // opening stock came from.
    final ids = <int>[];
    for (final (name, category, unit, retail, cost, stock) in products) {
      final row =
          Product(
              name: name,
              category: category,
              unit: unit,
              buyingCost: cost,
              // The floor a sale may not go below. Set just under retail so the
              // discount guard has room to be exercised without being pointless.
              limitPrice: cost * 1.05,
              retailPrice: retail,
              stockCount: stock,
            ).toRow()
            ..['active'] = 1
            ..['created_at'] = DateTime.now().toIso8601String();
      final id = await d.insert('products', row);
      ids.add(id);
      await d.insert('stock_moves', {
        'product_id': id,
        'flow': 'in',
        'volume': stock,
        'unit_cost': cost,
        'operator': 'manager',
        'reason': 'initial stock',
        'at': DateTime.now().toIso8601String(),
      });
    }

    // The photographs. After the loop, because it needs the row ids the loop
    // handed back.
    await _photographStock(ids);

    // Sales across the last three weeks, so Reports has a shape rather than a
    // single spike, and the dashboard's week figure differs from its day one.
    final rng = Random(7);
    final now = DateTime.now();
    var takings = 0.0;

    for (var day = 20; day >= 0; day--) {
      final when = now.subtract(Duration(days: day, hours: rng.nextInt(9)));
      // A mini market takes far more, far smaller sales than an agrovet, and
      // Sunday is its busiest day rather than its quietest.
      final lines = switch (when.weekday) {
        DateTime.sunday => 6 + rng.nextInt(6),
        DateTime.saturday => 7 + rng.nextInt(7),
        _ => 3 + rng.nextInt(5),
      };
      if (lines == 0) continue;

      final receiptNo = await db.nextReceiptNo();
      final channel = rng.nextInt(10) < 8 ? 'cash' : 'mobile';
      var total = 0.0;
      var cost = 0.0;
      final chosen = <(int, double, double, double, String)>[];

      for (var i = 0; i < lines; i++) {
        final k = rng.nextInt(products.length);
        final qty = 1.0 + rng.nextInt(3);
        final (name, _, _, retail, buy, _) = products[k];
        chosen.add((ids[k], qty, retail, buy, name));
        total += qty * retail;
        cost += qty * buy;
      }

      await d.transaction((txn) async {
        final saleId = await txn.insert('sales', {
          'receipt_no': receiptNo,
          'at': when.toIso8601String(),
          'operator': 'manager',
          'channel': channel,
          'total': total,
          'cash_received': total,
          'change_due': 0,
        });
        for (final (productId, qty, retail, buy, name) in chosen) {
          await txn.rawUpdate(
            'UPDATE products SET stock_count = MAX(0, stock_count - ?) '
            'WHERE id = ?',
            [qty, productId],
          );
          // No unit_cost column on this product's sale_items: it keeps the
          // cost of goods on the journal rather than on the line, which is
          // why the ledger post below is where the margin comes from.
          await txn.insert('sale_items', {
            'sale_id': saleId,
            'product_id': productId,
            'name': name,
            'qty': qty,
            'unit_price': retail,
            'total': qty * retail,
          });
          await txn.insert('stock_moves', {
            'product_id': productId,
            'flow': 'out',
            'volume': qty,
            'unit_cost': buy,
            'operator': 'manager',
            'reason': 'sale $receiptNo',
            'at': when.toIso8601String(),
          });
        }
      });

      await Ledger.postSale(
        receiptNo: receiptNo,
        channel: channel,
        total: total,
        costOfGoods: cost,
        operator: 'manager',
        at: when,
      );
      takings += total;
    }

    // A few running costs, so the P&L has an expense side.
    for (final (what, amount, daysAgo) in [
      ('Shop rent, this month', 700000.0, 14),
      ('Yaka units', 145000.0, 10),
      ('Fridge repair', 90000.0, 6),
      ('Cleaner, weekly', 40000.0, 1),
    ]) {
      await Ledger.postExpense(
        amount: amount,
        memo: what,
        operator: 'manager',
        at: now.subtract(Duration(days: daysAgo)),
      );
    }

    print(
      'seeded ${p.companyName}: ${ids.length} products, '
      'UGX ${takings.toStringAsFixed(0)} taken over 21 days',
    );
  });
}

/// Puts the demo photographs on the stock that has one.
///
/// Copied from `docs/demo_photos/` rather than fetched: this till works with
/// no connection at all, and a seeder that needed one would be a poor
/// advertisement for that. `scripts/fetch_demo_photos.py` put them there once.
///
/// **Not every line gets one, on purpose.** A real shop photographs some of
/// its stock and never gets round to the rest, and both states have to look
/// right, so the screenshots exercise the initials fallback rather than
/// leaving it to the tests alone. Public-domain photographs of specific
/// medicines and agricultural inputs are also genuinely scarce, which is why
/// several of these are null rather than wrong.
Future<void> _photographStock(List<int> ids) async {
  // Parallel to the products list above, by position.
  const slugs = <String?>[
    'rice',
    // No posho photograph: a shop where every single line is photographed is
    // not what one looks like, and the initials fallback should show up in the
    // pictures as well as in the tests.
    null,
    'sugar',
    'cooking-oil',
    'beans',
    'bread',
    'milk',
    // The only public-domain 'eggs' worth having read as a worker in a
    // hatchery rather than as a tray of eggs on a shelf.
    null,
    'soda',
    'bottled-water',
    'bar-soap',
    null,
    null,
    null,
  ];

  final root = Directory.current.path;
  final photos = await PhotoStore.directory();
  var put = 0, wanted = 0;

  for (var i = 0; i < ids.length && i < slugs.length; i++) {
    final slug = slugs[i];
    if (slug == null) continue;
    wanted++;

    final from = File('$root/../docs/demo_photos/supermarket_pos/$slug.jpg');
    if (!from.existsSync()) continue;

    final to = File('${photos.path}/product_${ids[i]}.jpg');
    await from.copy(to.path);
    await PosDatabase.instance.setProductImage(ids[i], to.path);
    put++;
  }

  // Loud rather than quiet: a photograph that failed to copy would otherwise
  // show up as initials in a screenshot nobody looks at twice.
  print(
    put == wanted
        ? '  $put products photographed'
        : '  WARNING: $put of $wanted photographs copied',
  );
}

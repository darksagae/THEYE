// Demo data for Agri POS. Run with: flutter test tool/seed_demo.dart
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
import 'package:agri_pos/config/pos_config.dart';
import 'package:agri_pos/config/theye_storage.dart';
import 'package:agri_pos/db/pos_database.dart';
import 'package:agri_pos/models/models.dart';
import 'package:agri_pos/services/inventory_transactions.dart';
import 'package:agri_pos/services/ledger.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  // The folder the app itself uses for product pictures; see main.dart.
  PhotoStore.configureDirectory(TheyeStorage.photos);

  test('seed a stocked agri shop', () async {
    final p = PosConfig.instance.profile;
    p.companyName = 'Namulonge Agrovet';
    p.tagline = 'Seed, feed and veterinary';
    p.addressLine = 'Gayaza Road, Namulonge';
    p.phone1 = '+256 772 118 402';
    p.email = 'counter@namulongeagrovet.ug';
    p.taxEnabled = true;
    p.tin = '1001987654';
    p.vatRate = 18;
    p.currency = 'UGX';
    p.receiptFooter = 'Seed is not returnable once the packet is opened.';
    p.setupComplete = true;
    // The config method only copies the file and hands back where it landed;
    // it does not touch the profile itself, so the caller is the one that
    // has to record the path before saving.
    p.loginImagePath = await PosConfig.instance.importLoginImage(
      '../docs/demo_photos/agri_pos/login.jpg',
    );
    await PosConfig.instance.save();

    final db = PosDatabase.instance;
    final d = await db.db;

    // The catalogue. Buying cost as well as retail, because the books cannot
    // report a gross margin without it and an empty margin column on the
    // Reports screen looks like a bug.
    // `unit` matters here: the shop sells fertiliser by the bag and vaccine by
    // the vial, and a receipt that says "1 DAP fertiliser" reads as a mistake.
    final products = <(String, String, String, double, double, double)>[
      ('Maize seed Longe 10H, 2kg', 'Seed', 'pkt', 28000, 21000, 40),
      ('Bean seed NABE 15, 5kg', 'Seed', 'pkt', 45000, 34000, 22),
      ('DAP fertiliser, 50kg', 'Fertiliser', 'bag', 190000, 158000, 14),
      ('Urea, 50kg', 'Fertiliser', 'bag', 175000, 146000, 11),
      ('NPK 17-17-17, 50kg', 'Fertiliser', 'bag', 205000, 172000, 8),
      ('Rocket 44 EC, 1L', 'Pesticide', 'btl', 42000, 33000, 26),
      ('Dudu Acelamectin, 100ml', 'Pesticide', 'btl', 15000, 11000, 48),
      ('Layers mash, 70kg', 'Feed', 'bag', 132000, 112000, 19),
      ('Broiler starter, 20kg', 'Feed', 'bag', 48000, 40000, 31),
      ('Knapsack sprayer, 16L', 'Equipment', 'pc', 145000, 118000, 6),
      ('Watering can, 10L', 'Equipment', 'pc', 22000, 16000, 17),
      ('Newcastle vaccine, 100 doses', 'Veterinary', 'vial', 9000, 6500, 52),
      ('Oxytetracycline 20%, 100ml', 'Veterinary', 'btl', 27000, 21000, 24),
      // Deliberately below its threshold, so the low-stock warning has
      // something to warn about.
      ('Copper fungicide, 1kg', 'Pesticide', 'pkt', 38000, 30000, 2),
    ];

    final ids = <int>[];
    for (final (name, category, unit, retail, cost, stock) in products) {
      ids.add(
        await InventoryTransactions.addProduct(
          product: Product(
            name: name,
            category: category,
            unit: unit,
            buyingCost: cost,
            // The floor a sale may not go below. Set just under retail so the
            // discount guard has room to be exercised without being pointless.
            limitPrice: cost * 1.05,
            retailPrice: retail,
            stockCount: stock,
          ),
          operator: 'manager',
        ),
      );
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
      // Saturdays are busy, Sundays are not — a flat number per day reads as
      // generated the moment anybody looks at the chart.
      final lines = switch (when.weekday) {
        DateTime.sunday => rng.nextInt(2),
        DateTime.saturday => 2 + rng.nextInt(4),
        _ => 1 + rng.nextInt(3),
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
          await txn.insert('sale_items', {
            'sale_id': saleId,
            'product_id': productId,
            'name': name,
            'qty': qty,
            'unit_price': retail,
            'unit_cost': buy,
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
      ('Shop rent, this month', 450000.0, 12),
      ('Yaka units', 60000.0, 9),
      ('Transport from Kampala', 85000.0, 5),
      ('Airtime and data', 30000.0, 2),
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
    'maize-seed', //           0  Maize seed Longe 10H
    'bean-seed', //            1  Bean seed NABE 15
    // No CC0 photograph of an actual 50kg fertiliser sack exists -- a
    // former 'dap-fertiliser' entry here was a title-filter false
    // positive ("Nature's Fertilizer", an unrelated hiking-trail sign),
    // worse than initials because it was actively wrong rather than
    // merely absent. All three fertiliser rows keep the initials fallback
    // until a real one turns up. Below that: reused across rows that are
    // visually the same *kind* of thing -- any bottle of liquid chemical
    // or bagged feed looks like any other in a photograph, and a real shop
    // photographs the category, not every SKU. Still no CC0 photograph
    // exists of a knapsack sprayer or of blue copper-fungicide powder
    // specifically -- searched a dozen phrasings each, nothing but wrong
    // subjects (a garden hose nozzle, cattle in a dipping chute). Those
    // two keep initials too.
    null, //                   2  DAP fertiliser
    null, //                   3  Urea
    null, //                   4  NPK 17-17-17
    'chemical-bottles', //     5  Rocket 44 EC (pesticide)
    'chemical-bottles', //     6  Dudu Acelamectin (pesticide)
    'grain-sacks', //          7  Layers mash
    'grain-sacks', //          8  Broiler starter
    null, //                   9  Knapsack sprayer
    'watering-can', //        10  Watering can
    'medicine-bottles', //    11  Newcastle vaccine
    'medicine-bottles', //    12  Oxytetracycline
    null, //                  13  Copper fungicide
  ];

  final root = Directory.current.path;
  final photos = await PhotoStore.directory();
  var put = 0, wanted = 0;

  for (var i = 0; i < ids.length && i < slugs.length; i++) {
    final slug = slugs[i];
    if (slug == null) continue;
    wanted++;

    final from = File('$root/../docs/demo_photos/agri_pos/$slug.jpg');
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

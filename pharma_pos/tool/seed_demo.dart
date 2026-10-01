// Demo data for Pharma POS. Run with: flutter test tool/seed_demo.dart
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
import 'package:pharma_pos/config/pos_config.dart';
import 'package:pharma_pos/config/theye_storage.dart';
import 'package:pharma_pos/db/pos_database.dart';
import 'package:pharma_pos/models/models.dart';
import 'package:pharma_pos/services/ledger.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  // The folder the app itself uses for product pictures; see main.dart.
  PhotoStore.configureDirectory(TheyeStorage.photos);

  test('seed a stocked pharmacy', () async {
    final p = PosConfig.instance.profile;
    p.companyName = 'Nakawa Family Pharmacy';
    p.tagline = 'Open seven days';
    p.addressLine = 'Shop 4, Nakawa Market, Kampala';
    p.phone1 = '+256 772 445 189';
    p.email = 'counter@nakawapharmacy.ug';
    p.taxEnabled = true;
    p.tin = '1002345678';
    p.vatRate = 18;
    p.currency = 'UGX';
    p.receiptFooter = 'Goods once sold are not returnable without a receipt.';
    p.setupComplete = true;
    // The config method only copies the file and hands back where it landed;
    // it does not touch the profile itself, so the caller is the one that
    // has to record the path before saving.
    p.loginImagePath = await PosConfig.instance.importLoginImage(
      '../docs/demo_photos/pharma_pos/login.jpg',
    );
    await PosConfig.instance.save();

    final db = PosDatabase.instance;
    final d = await db.db;

    // The catalogue. Buying cost as well as retail, because the books cannot
    // report a gross margin without it and an empty margin column on the
    // Reports screen looks like a bug.
    // Batch, expiry and supplier are what this product has that its siblings
    // do not, and the first two are what a pharmacy is actually inspected on —
    // so the demo data carries real ones, including one item close enough to
    // expiry to make the warning fire.
    final products = <(String, String, String, double, double, double)>[
      (
        'Paracetamol 500mg, 100 tabs',
        'Analgesic',
        'Kampala Pharmaceutical',
        12000,
        8500,
        64,
      ),
      (
        'Ibuprofen 400mg, 30 tabs',
        'Analgesic',
        'Kampala Pharmaceutical',
        6000,
        4200,
        88,
      ),
      (
        'Amoxicillin 250mg, 21 caps',
        'Antibiotic',
        'Abacus Parenteral',
        18500,
        13000,
        42,
      ),
      (
        'Coartem 20/120, 24 tabs',
        'Antimalarial',
        'Abacus Parenteral',
        15000,
        11000,
        51,
      ),
      (
        'ORS sachets, 10',
        'Rehydration',
        'Joint Medical Store',
        7000,
        4800,
        120,
      ),
      (
        'Zinc 20mg, 10 tabs',
        'Paediatric',
        'Joint Medical Store',
        4500,
        3000,
        96,
      ),
      (
        'Cetirizine 10mg, 10 tabs',
        'Antihistamine',
        'Kampala Pharmaceutical',
        5000,
        3300,
        74,
      ),
      (
        'Metformin 500mg, 60 tabs',
        'Chronic',
        'Cipla Quality Chemicals',
        22000,
        16500,
        28,
      ),
      (
        'Amlodipine 5mg, 30 tabs',
        'Chronic',
        'Cipla Quality Chemicals',
        14000,
        10000,
        33,
      ),
      (
        'Cough syrup, 100ml',
        'Respiratory',
        'Kampala Pharmaceutical',
        9500,
        6500,
        47,
      ),
      ('Surgical spirit, 200ml', 'Consumable', 'Surgipharm', 5500, 3600, 58),
      ('Gauze roll', 'Consumable', 'Surgipharm', 3000, 1800, 130),
      (
        'Latex gloves, box of 100',
        'Consumable',
        'Surgipharm',
        32000,
        25000,
        15,
      ),
      ('Digital thermometer', 'Device', 'Surgipharm', 25000, 18000, 12),
      // Deliberately below its threshold, so the low-stock warning has
      // something to warn about.
      ('Insulin syringes, 100', 'Device', 'Surgipharm', 45000, 36000, 2),
    ];

    // This product has no InventoryTransactions service — its Inventory screen
    // writes the row itself — so the seeder does the same two writes that
    // screen does: the product, and the stock_moves line recording where the
    // opening stock came from.
    final ids = <int>[];
    for (final (name, category, supplier, retail, cost, stock) in products) {
      final row =
          Product(
              name: name,
              category: category,
              buyingCost: cost,
              // The floor a sale may not go below. Set just under retail so the
              // discount guard has room to be exercised without being pointless.
              limitPrice: cost * 1.05,
              retailPrice: retail,
              stockCount: stock,
              batchNo: 'B${2400 + ids.length}',
              supplier: supplier,
              // One item three weeks out, so the expiry warning has something to
              // warn about; the rest comfortably ahead.
              expiryDate: ids.isEmpty
                  ? DateTime.now().add(const Duration(days: 21))
                  : DateTime.now().add(Duration(days: 200 + ids.length * 40)),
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
      // Steadier than a shop: a pharmacy's Monday looks much like its Friday,
      // and Sunday is quieter but not closed.
      final lines = switch (when.weekday) {
        DateTime.sunday => 2 + rng.nextInt(3),
        _ => 4 + rng.nextInt(5),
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
          // Three columns this product has and its siblings do not. Left at
          // sensible values rather than omitted, so the Sales Ledger screen
          // has something in every column.
          'pay_method': channel == 'mobile' ? 'MTN MoMo' : 'Cash',
          'discount': 0,
          'commission': 0,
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
      ('Shop rent, this month', 550000.0, 13),
      ('Yaka units', 95000.0, 9),
      ('NDA licence renewal', 250000.0, 7),
      ('Delivery from the wholesaler', 60000.0, 3),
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
    'paracetamol', // 0  Paracetamol 500mg
    'ibuprofen', //    1  Ibuprofen 400mg
    'amoxicillin', //  2  Amoxicillin 250mg
    'antimalarial', // 3  Coartem
    // Still nothing usable in the public domain for these three -- ORS
    // sachets, surgical spirit and gauze all turn up nothing that is
    // recognisably the product rather than a generic bottle or a wartime
    // bandaging illustration, which would mislead worse than initials.
    null, //           4  ORS sachets
    null, //           5  Zinc
    null, //           6  Cetirizine
    null, //           7  Metformin
    null, //           8  Amlodipine
    'cough-syrup', //  9  Cough syrup
    null, //          10  Surgical spirit
    null, //          11  Gauze roll
    'gloves', //      12  Latex gloves
    'thermometer', // 13  Digital thermometer
    'syringes', //    14  Insulin syringes
  ];

  final root = Directory.current.path;
  final photos = await PhotoStore.directory();
  var put = 0, wanted = 0;

  for (var i = 0; i < ids.length && i < slugs.length; i++) {
    final slug = slugs[i];
    if (slug == null) continue;
    wanted++;

    final from = File('$root/../docs/demo_photos/pharma_pos/$slug.jpg');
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

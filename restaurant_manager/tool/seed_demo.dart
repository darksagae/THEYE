// Demo data for Restaurant Management. Run with: flutter test tool/seed_demo.dart
// A developer seed script, not shipped code: printing is how it reports.
// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:math';

import 'package:restaurant_manager/db/restaurant_manager_database.dart';
import 'package:theye_pos/theye_pos.dart';

Future<void> main() async {
  TheyeStorage.configure('RestaurantManager');
  RestaurantDatabase.initialiseFactory();
  final db = RestaurantDatabase.instance;
  Ledger.configure(
    database: () => db.db,
    vatRate: () => PosConfig.instance.profile.vatRate,
  );

  final config = PosConfig.instance;
  await config.load();
  config.profile
    ..companyName = 'The Lakeside Grill'
    ..phonePrimary = '0752334455'
    ..address = 'Ggaba Road, Kampala'
    ..currency = 'UGX'
    ..vatRate = 18
    ..setupComplete = true;
  await config.save();
  await config.importLoginImage(
    '../docs/demo_photos/restaurant_manager/login.jpg',
  );

  final rng = Random(31);
  for (final t in ['T1', 'T2', 'T3', 'T4', 'T5', 'T6', 'Bar 1', 'Bar 2']) {
    await db.addTable(t, seats: 2 + rng.nextInt(5));
  }

  final menu = <int>[];
  final menuNames = <int, String>{};
  for (final (name, price, cat) in [
    // Mains
    ('Beef Burger', 24000.0, 'mains'),
    ('Club Sandwich', 20000.0, 'mains'),
    ('Pizza', 35000.0, 'mains'),
    ('Chicken Wings', 26000.0, 'mains'),
    ('Hot Dog', 15000.0, 'mains'),
    ('Grilled Tilapia', 38000.0, 'mains'),
    ('Roast Chicken', 32000.0, 'mains'),
    ('Beef Curry', 28000.0, 'mains'),
    ('Spaghetti', 22000.0, 'mains'),
    ('Fried Rice', 18000.0, 'mains'),
    // Sides
    ('French Fries', 8000.0, 'sides'),
    ('Onion Rings', 9000.0, 'sides'),
    ('Chapati', 3000.0, 'sides'),
    ('Samosa', 4000.0, 'sides'),
    // Starters
    ('Garden Salad', 12000.0, 'starters'),
    ('Vegetable Soup', 10000.0, 'starters'),
    // Puddings
    ('Chocolate Cake', 11000.0, 'desserts'),
    ('Ice Cream', 8000.0, 'desserts'),
    ('Doughnut', 5000.0, 'desserts'),
    // Drinks
    ('Passion Juice', 6000.0, 'drinks'),
    ('Milkshake', 12000.0, 'drinks'),
    ('Coffee', 5000.0, 'drinks'),
  ]) {
    final id = await db.addMenuItem(name, price, category: cat);
    menu.add(id);
    menuNames[id] = name;
  }

  await _photographDishes(db, menu, menuNames);

  // Tickets in every state, so the terminal and the kitchen board both have
  // something realistic on them.
  for (var i = 0; i < 7; i++) {
    final order = await db.openOrder(operator: 'waiter');
    final lines = 1 + rng.nextInt(4);
    for (var l = 0; l < lines; l++) {
      await db.addLine(
        orderId: order.orderId,
        menuItemId: menu[rng.nextInt(menu.length)],
        quantity: 1 + rng.nextInt(2).toDouble(),
        note: rng.nextInt(6) == 0 ? 'no chilli' : '',
      );
    }
    if (i < 5) {
      await db.sendToKitchen(order.orderId);
      if (i < 2) {
        // Mark everything done so at least one ticket shows as READY.
        for (final line in await db.linesOf(order.orderId)) {
          await db.setLineState(line['id'] as int, 'done');
        }
      }
    }
    if (i == 6) {
      await db.settle(
        orderId: order.orderId,
        method: ['cash', 'mobile', 'bank'][rng.nextInt(3)],
        operator: 'cashier',
      );
    }
  }

  print('Restaurant seeded: ${(await db.openOrders()).length} open tickets.');
  await db.close();
}

/// Puts the demo photographs on the dishes.
///
/// Copied from `tool/sample_photos/` rather than fetched: these products
/// work with no connection at all, and a seeder that needed one would be a
/// poor advertisement for that. Real photographs, not coloured placeholders
/// with initials on them -- the whole argument for a picture-led grid is
/// that a waiter recognises the dish by sight. CC0 and public-domain shots
/// from Wikimedia Commons; see tool/sample_photos/SOURCES.txt. Full
/// coverage this time, so the grid is never caught proving the initials
/// fallback instead of the dish.
Future<void> _photographDishes(
  RestaurantDatabase db,
  List<int> menu,
  Map<int, String> menuNames,
) async {
  final root = Directory.current.path;
  final photoDir = Directory('$root/tool/sample_photos');
  final photos = await PhotoStore.directory();
  var put = 0;

  for (final id in menu) {
    final slug = menuNames[id]!.toLowerCase().replaceAll(' ', '_');
    final from = File('${photoDir.path}/$slug.jpg');
    if (!from.existsSync()) {
      print('  no photograph for $slug at ${from.path}');
      continue;
    }
    final to = File('${photos.path}/dish_$id.jpg');
    await from.copy(to.path);
    await db.setMenuItemImage(id, to.path);
    put++;
  }

  print(
    put == menu.length
        ? '  $put dishes photographed'
        : '  WARNING: $put of ${menu.length} photographs copied',
  );
}

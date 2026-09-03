// Demo data for Restaurant Management. Run with: flutter test tool/seed_demo.dart
// A developer seed script, not shipped code: printing is how it reports.
// ignore_for_file: avoid_print

import 'dart:math';

import 'package:restaurant_manager/db/restaurant_manager_database.dart';
import 'package:theye_pos/theye_pos.dart';

Future<void> main() async {
  TheyeStorage.configure('RestaurantManager');
  RestaurantDatabase.initialiseFactory();
  final db = RestaurantDatabase.instance;
  Ledger.configure(database: () => db.db, vatRate: () => PosConfig.instance.profile.vatRate);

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

  final rng = Random(31);
  for (final t in ['T1','T2','T3','T4','T5','T6','Bar 1','Bar 2']) {
    await db.addTable(t, seats: 2 + rng.nextInt(5));
  }

  final menu = <int>[];
  for (final (name, price, cat) in [
    ('Pilau with beef', 18000.0, 'Mains'),
    ('Grilled tilapia', 32000.0, 'Mains'),
    ('Chicken luwombo', 26000.0, 'Mains'),
    ('Matoke and groundnut', 15000.0, 'Mains'),
    ('Rolex', 6000.0, 'Snacks'),
    ('Chips masala', 12000.0, 'Snacks'),
    ('Soda', 2500.0, 'Drinks'),
    ('Bottled water', 2000.0, 'Drinks'),
    ('Fresh juice', 7000.0, 'Drinks'),
    ('Coffee', 5000.0, 'Drinks'),
  ]) {
    menu.add(await db.addMenuItem(name, price, category: cat));
  }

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
        method: ['cash','mobile','bank'][rng.nextInt(3)],
        operator: 'cashier',
      );
    }
  }

  print('Restaurant seeded: ${(await db.openOrders()).length} open tickets.');
  await db.close();
}

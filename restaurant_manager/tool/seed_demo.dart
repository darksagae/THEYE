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

  await _photographDishes(db, menu);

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

/// Puts the demo photographs on the dishes that have one.
///
/// Copied from `docs/demo_photos/` rather than fetched: these products work
/// with no connection at all, and a seeder that needed one would be a poor
/// advertisement for that. `scripts/fetch_demo_photos.py` is what put them
/// there, once.
///
/// **Not every dish gets one, on purpose.** A real kitchen photographs some of
/// its menu and never gets round to the rest, and both states have to look
/// right — so the screenshots exercise the initials fallback rather than
/// leaving it to the tests alone.
Future<void> _photographDishes(RestaurantDatabase db, List<int> menu) async {
  // Parallel to the menu list above, by position, and the same length as it.
  // Both matter: one entry short at the front and every dish after the gap
  // wears its neighbour's photograph, which is how this list first shipped --
  // grilled tilapia showed a picture of chicken luwombo, and the coffee at the
  // end fell off and showed its initials.
  const slugs = <String?>[
    'pilau-with-beef', //   0  Pilau with beef
    'grilled-tilapia', //   1  Grilled tilapia
    'chicken-luwombo', //   2  Chicken luwombo
    'matoke-groundnut', //  3  Matoke and groundnut
    null, //                4  Rolex -- still nothing usable in the public
    //                         domain for a chapati-egg wrap
    'chips-masala', //      5  Chips masala
    'soda', //              6  Soda
    'bottled-water', //     7  Bottled water
    'fresh-juice', //       8  Fresh juice
    'coffee', //            9  Coffee
  ];

  final root = Directory.current.path;
  final photos = await PhotoStore.directory();
  var put = 0;

  for (var i = 0; i < menu.length && i < slugs.length; i++) {
    final slug = slugs[i];
    if (slug == null) continue;

    final from = File('$root/../docs/demo_photos/restaurant_manager/$slug.jpg');
    if (!from.existsSync()) {
      print('  no photograph for $slug at ${from.path}');
      continue;
    }
    final to = File('${photos.path}/dish_${menu[i]}.jpg');
    await from.copy(to.path);
    await db.setMenuItemImage(menu[i], to.path);
    put++;
  }

  // Loud rather than quiet: a photograph that failed to copy would otherwise
  // show up as initials in a screenshot nobody looks at twice.
  final wanted = slugs.where((s) => s != null).length;
  print(
    put == wanted
        ? '  $put dishes photographed'
        : '  WARNING: $put of $wanted photographs copied',
  );
}

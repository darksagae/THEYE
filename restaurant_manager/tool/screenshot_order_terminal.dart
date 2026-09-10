// Screenshots of the Order Terminal restructure -- the ticket as a card
// instead of a pane, the ticket detail screen it opens onto, the picture
// grid at each tile size, and the new Settings section.
//
//   flutter test tool/screenshot_order_terminal.dart
//
// Writes PNGs to build/screenshots/. A developer tool, not shipped code --
// see tool/render_bill.dart and secondary_manager/tool/seed_demo.dart for
// the same pattern used elsewhere in this repo.
// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:restaurant_manager/db/restaurant_manager_database.dart';
import 'package:restaurant_manager/screens/menu_display_section.dart';
import 'package:restaurant_manager/screens/order_terminal_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

Widget _app(Widget home, {required GlobalKey boundaryKey}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: GlassLiquidTheme.materialTheme(Brightness.light),
  home: Scaffold(body: RepaintBoundary(key: boundaryKey, child: home)),
);

Future<void> _settle(WidgetTester tester) async {
  // Inside tester.runAsync, pump(duration) still only advances the fake
  // frame clock -- it does not wait for the real database Future _load()
  // is awaiting. A real delay does, and the pump after it picks up
  // whatever setState that real work triggered while we waited.
  await tester.pump();
  await Future<void>.delayed(const Duration(milliseconds: 400));
  await tester.pump();
  await Future<void>.delayed(const Duration(milliseconds: 400));
  await tester.pump();
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String path) async {
  final boundary =
      key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1.0);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
  print('wrote $path');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Mandatory: without it every GoogleFonts.poppins call in this tree
  // reaches for the network and the test hangs rather than fails -- see
  // shared/theye_ui/test/glass_gallery_golden_test.dart, which hit the
  // same thing first.
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('order terminal, ticket detail and menu display', (
    tester,
  ) async {
    final out = Directory('build/screenshots');
    if (!out.existsSync()) out.createSync(recursive: true);

    // Everything below does real I/O -- sqlite over FFI, real files -- which
    // needs the real event loop rather than the fake clock pump() drives.
    // Without this, OrderTerminalScreen's own database read (kicked off,
    // unawaited, from initState) never gets a reply and the test hangs
    // rather than fails; see the note on tester.runAsync in flutter_test.
    await tester.runAsync(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfiNoIsolate;
      final tmp = Directory.systemTemp.createTempSync('rest_shot_');
      RestaurantDatabase.debugDatabasePath = '${tmp.path}/test.db';
      final db = RestaurantDatabase.instance;
      Ledger.configure(database: () => db.db, vatRate: () => 0);

      PosConfig.instance.profile
        ..companyName = 'Kyanja Bistro'
        ..currency = 'UGX';
      Session.instance
        ..username = 'manager'
        ..role = 'manager';

      // Most houses run one department -- restaurant only -- which is
      // exactly why the menu grid can afford to be picture-led rather than
      // a dense list: there is little of it.
      await db.chooseDepartments(['restaurant']);

      const dishes = [
        ('Grilled Tilapia', 38000.0, 'mains'),
        ('Beef Pilau', 26000.0, 'mains'),
        ('Chicken Skewers', 22000.0, 'mains'),
        ('Passion Juice', 9000.0, 'drinks'),
        ('Rolex Wrap', 12000.0, 'snacks'),
        ('Garden Salad', 15000.0, 'starters'),
      ];
      final photoDir = Directory('tool/sample_photos');
      final menuIds = <int>[];
      for (final (name, price, category) in dishes) {
        final id = await db.addMenuItem(name, price, category: category);
        menuIds.add(id);
        final slug = name.toLowerCase().replaceAll(' ', '_');
        final photo = File('${photoDir.path}/$slug.jpg');
        if (photo.existsSync()) {
          await db.setMenuItemImage(id, photo.path);
        }
      }

      final order = await db.openOrder(kind: 'dine_in', operator: 'manager');
      await db.addLine(orderId: order.orderId, menuItemId: menuIds[0]);
      await db.addLine(orderId: order.orderId, menuItemId: menuIds[3]);

      tester.view.physicalSize = const Size(1440, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // ----------------------------------------------------- 1. the terminal
      final terminalKey = GlobalKey();
      await tester.pumpWidget(
        _app(const OrderTerminalScreen(), boundaryKey: terminalKey),
      );
      await _settle(tester);

      // The seed opened the order straight through the database, the way a
      // fresh boot leaves every ticket: listed, but none of them selected.
      // A person picks a ticket off that list before the summary card (and
      // its receipt_long icon) exists at all -- do the same here.
      await tester.tap(find.text(order.ticketNo));
      await _settle(tester);
      await _capture(tester, terminalKey, '${out.path}/order_terminal.png');

      // --------------------------------------------- 2. the ticket, expanded
      //
      // Reached the way a person reaches it: tap the summary card. Its icon
      // is the one place Icons.receipt_long appears before the ticket screen
      // itself is open.
      await tester.tap(find.byIcon(Icons.receipt_long));
      await _settle(tester);
      await _capture(tester, terminalKey, '${out.path}/ticket_detail.png');

      // Back to the terminal, and switch the grid to Large tiles -- read
      // once, in initState, so this needs a fresh screen rather than a live
      // toggle.
      await db.setMenuTileSize('large');
      final largeKey = GlobalKey();
      await tester.pumpWidget(
        _app(const OrderTerminalScreen(), boundaryKey: largeKey),
      );
      await _settle(tester);
      await _capture(
        tester,
        largeKey,
        '${out.path}/order_terminal_large.png',
      );
      await db.setMenuTileSize('comfortable');

      // ------------------------------------------------- 4. Settings section
      tester.view.physicalSize = const Size(560, 420);
      final settingsKey = GlobalKey();
      await tester.pumpWidget(
        _app(
          const Padding(
            padding: EdgeInsets.all(20),
            child: MenuDisplaySection(),
          ),
          boundaryKey: settingsKey,
        ),
      );
      await _settle(tester);
      await _capture(
        tester,
        settingsKey,
        '${out.path}/menu_display_setting.png',
      );

      await db.close();
    });
  });
}

// Seeds a small, real menu and a couple of real tickets, then pushes them
// for real to the live portal (portal.theye.7void.uk, company "Argon") using
// the exact same CloudSync the shipped app uses -- a real HTTPS POST to
// /api/sync/tables and /api/sync/rows, not a mock. Also captures screenshots
// of the till showing the result.
//
//   PORTAL_TOKEN=<token from /api/sync/bind-machine> \
//     flutter test tool/live_demo_seed_and_push.dart
//
// Writes PNGs to build/screenshots/. A one-off demo tool, not shipped code --
// same font-loading/capture pattern as tool/screenshot_order_terminal.dart.
// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:restaurant_manager/db/cloud_tables.dart';
import 'package:restaurant_manager/db/restaurant_manager_database.dart';
import 'package:restaurant_manager/screens/home.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

Widget _app(
  Widget home, {
  required GlobalKey boundaryKey,
  Brightness brightness = Brightness.dark,
}) => ChangeNotifierProvider(
  create: (_) => ThemeProvider()
    ..setThemeMode(
      brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
    ),
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: GlassLiquidTheme.materialTheme(brightness),
    home: Scaffold(
      body: RepaintBoundary(
        key: boundaryKey,
        child: Container(
          color: GlassLiquidTheme.currentBackground,
          child: home,
        ),
      ),
    ),
  ),
);

Future<void> _loadIcons() async {
  for (final dir in [
    '/root/flutter/bin/cache/artifacts/material_fonts',
    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts',
  ]) {
    final f = File('$dir/MaterialIcons-Regular.otf');
    if (!f.existsSync()) continue;
    final loader = FontLoader('MaterialIcons')
      ..addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
    await loader.load();
    return;
  }
  print('material icon font not found -- icons will render as boxes');
}

Future<void> _loadAwesome() async {
  final roots = Directory('/root/.pub-cache/hosted/pub.dev')
      .listSync()
      .whereType<Directory>()
      .where((d) => d.path.contains('font_awesome_flutter-'));
  if (roots.isEmpty) return;
  const families = {
    'FontAwesomeSolid': 'Solid-900',
    'FontAwesomeRegular': 'Regular-400',
    'FontAwesomeBrands': 'Brands-Regular-400',
  };
  for (final root in roots) {
    for (final MapEntry(key: family, value: suffix) in families.entries) {
      final matches = Directory('${root.path}/lib/fonts')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('$suffix.otf'))
          .where(
            (f) => suffix.startsWith('Brands') == f.path.contains('Brands'),
          );
      if (matches.isEmpty) continue;
      final loader = FontLoader('packages/font_awesome_flutter/$family')
        ..addFont(
          Future.value(matches.first.readAsBytesSync().buffer.asByteData()),
        );
      await loader.load();
    }
  }
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await Future<void>.delayed(const Duration(milliseconds: 400));
  await tester.pump();
  await Future<void>.delayed(const Duration(milliseconds: 400));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 300));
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
  // flutter_test's mocked HttpOverrides answers every HttpClient request
  // with a bare 400, regardless of runAsync -- CloudSync's real push to
  // the real portal would silently "fail" against that mock rather than
  // ever leaving the process. Dropping back to dart:io's own HttpClient
  // is the same fix tool/seed_archive.dart (movie_box) needed for the
  // same reason.
  HttpOverrides.global = null;
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('seed real tickets and push to the live portal', (
    tester,
  ) async {
    final out = Directory('build/screenshots');
    if (!out.existsSync()) out.createSync(recursive: true);

    await tester.runAsync(() async {
      await _loadIcons();
      await _loadAwesome();

      final token = Platform.environment['PORTAL_TOKEN'];
      if (token == null || token.isEmpty) {
        throw StateError('Set PORTAL_TOKEN to the token from bind-machine.');
      }

      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfiNoIsolate;
      final tmp = Directory.systemTemp.createTempSync('rest_live_demo_');
      TheyeStorage.configure('RestaurantManagerDemo');
      RestaurantDatabase.debugDatabasePath = '${tmp.path}/test.db';
      final db = RestaurantDatabase.instance;
      Ledger.configure(database: () => db.db, vatRate: () => 0);

      // The real thing: a live HTTPS sync against portal.theye.7void.uk,
      // company Argon, using the token bind-machine just issued for this
      // machine. No fakes below this line.
      CloudSync.configure(
        database: () => db.db,
        tables: cloudTables,
        portalUrl: () => 'https://portal.theye.7void.uk',
        token: () => token,
        machineId: () => 'demo-till-01',
        enabled: () => true,
        siteId: () => 'main',
        siteName: () => 'Front Counter',
      );

      PosConfig.instance.profile
        ..companyName = 'Argon'
        ..currency = 'UGX'
        ..mode = OperationMode.both
        ..portalUrl = 'https://portal.theye.7void.uk'
        ..cloudToken = token
        ..siteId = 'main'
        ..branchName = 'Front Counter';
      Session.instance
        ..username = '7Voidlabs'
        ..role = 'manager';

      await db.chooseDepartments(['restaurant']);

      const dishes = [
        ('Beef Burger', 24000.0, 'mains'),
        ('Grilled Tilapia', 38000.0, 'mains'),
        ('Chapati', 3000.0, 'sides'),
        ('Passion Juice', 6000.0, 'drinks'),
        ('Chocolate Cake', 11000.0, 'desserts'),
      ];
      final menuIds = <int>[];
      for (final (name, price, category) in dishes) {
        final id = await db.addMenuItem(name, price, category: category);
        menuIds.add(id);
      }

      final order = await db.openOrder(kind: 'dine_in', operator: '7Voidlabs');
      await db.addLine(orderId: order.orderId, menuItemId: menuIds[0]);
      await db.addLine(orderId: order.orderId, menuItemId: menuIds[1]);
      await db.addLine(orderId: order.orderId, menuItemId: menuIds[3]);

      final order2 = await db.openOrder(
        kind: 'takeaway',
        operator: '7Voidlabs',
      );
      await db.addLine(orderId: order2.orderId, menuItemId: menuIds[2]);
      await db.addLine(orderId: order2.orderId, menuItemId: menuIds[4]);

      print('-- seeded ${dishes.length} menu items and 2 tickets locally --');
      print('-- pushing to portal.theye.7void.uk (company Argon) --');
      await CloudSync.instance.pushAll(full: true);
      print('-- push complete: ${CloudSync.instance.statusLine} --');
      if (CloudSync.instance.lastError != null) {
        print('-- SYNC ERROR: ${CloudSync.instance.lastError} --');
      }

      GlassLiquidTheme.applyBrightness(Brightness.dark);
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final terminalKey = GlobalKey();
      await tester.pumpWidget(
        _app(const RestaurantHome(), boundaryKey: terminalKey),
      );
      await _settle(tester);
      await _capture(
        tester,
        terminalKey,
        '${out.path}/live_terminal.png',
      );

      final settingsKey = GlobalKey();
      await tester.pumpWidget(
        _app(
          PosSettingsScreen(database: () async => db.db),
          boundaryKey: settingsKey,
        ),
      );
      await _settle(tester);
      await tester.dragUntilVisible(
        find.text('Cloud backup'),
        find.byType(Scrollable).first,
        const Offset(0, -400),
      );
      await _settle(tester);
      await _capture(
        tester,
        settingsKey,
        '${out.path}/live_cloud_status.png',
      );

      await db.close();
    });
  });
}

// Screenshots of the Settings screen's Cloud backup panel -- the offline/
// hybrid switch every product in this repo shares via theye_pos's
// PosSettingsScreen, and the fields it opens once "Also keep a cloud copy"
// is chosen: portal address, branch name, and the machine-linking flow.
//
//   flutter test tool/screenshot_hybrid_settings.dart
//
// Writes PNGs to build/screenshots/. A developer tool, not shipped code --
// same pattern as tool/screenshot_order_terminal.dart, whose font-loading
// and capture helpers this copies rather than imports (both are standalone
// scripts, not library code).
//
// Judge this tool by the PNGs it writes, not its exit code: see the note in
// screenshot_order_terminal.dart about the unawaited google_fonts exception
// that fires after every screenshot is already on disk.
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
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

// PosSettingsScreen reads ThemeProvider via context.watch (its Appearance
// section flips light/dark from here), so it needs the same provider
// RestaurantApp supplies in main.dart -- without it the screen never gets
// past its first build.
//
// ThemeProvider() defaults to ThemeMode.system, which its constructor
// resolves against the test binding's platform brightness -- not
// necessarily this function's `brightness` argument, and not necessarily
// settled by the time the first frame paints. loadFromPrefs() does the same
// async, off a temp/empty prefs store. Either one can flip
// GlassLiquidTheme's static palette out from under a widget that is mid
// rebuild, which is what painted one segmented-control row's text in the
// wrong (invisible-on-itself) palette the first time this ran. Forcing the
// mode explicitly, synchronously, sidesteps both.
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
  if (roots.isEmpty) {
    print('Font Awesome not found -- the segmented control icons will render as boxes');
    return;
  }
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
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('cloud backup panel, offline and hybrid', (tester) async {
    final out = Directory('build/screenshots');
    if (!out.existsSync()) out.createSync(recursive: true);

    await tester.runAsync(() async {
      await _loadIcons();
      await _loadAwesome();
      GlassLiquidTheme.applyBrightness(Brightness.dark);

      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfiNoIsolate;
      final tmp = Directory.systemTemp.createTempSync('rest_hybrid_shot_');
      // PosConfig.save() (fired by the toggle below) reaches through this to
      // find its company folder -- without it the tap that switches to
      // "Also keep a cloud copy" still redraws the panel correctly, but
      // throws right after, on the save.
      TheyeStorage.configure('RestaurantManager');
      RestaurantDatabase.debugDatabasePath = '${tmp.path}/test.db';
      final db = RestaurantDatabase.instance;
      Ledger.configure(database: () => db.db, vatRate: () => 0);

      // Mirrors main.dart's own CloudSync.configure call, so the panel reads
      // the same PosConfig-backed getters the real app wires it to -- this
      // is the actual hybrid wiring, not a stand-in for it.
      CloudSync.configure(
        database: () => db.db,
        tables: cloudTables,
        portalUrl: () => PosConfig.instance.profile.portalUrl,
        token: () => PosConfig.instance.profile.cloudToken,
        machineId: () => PosConfig.instance.profile.machineId,
        enabled: () => PosConfig.instance.profile.usesCloud,
        siteId: () => PosConfig.instance.profile.siteId,
        siteName: () => PosConfig.instance.profile.branchName,
      );

      PosConfig.instance.profile
        ..companyName = 'Kyanja Bistro'
        ..currency = 'UGX'
        ..mode = OperationMode.offlineOnly;
      Session.instance
        ..username = 'manager'
        ..role = 'manager';

      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final key = GlobalKey();
      await tester.pumpWidget(
        _app(
          PosSettingsScreen(database: () async => db.db),
          boundaryKey: key,
        ),
      );
      await _settle(tester);

      // The Cloud backup panel sits below Logo/Login image/Company/Currency/
      // Receipt design/Appearance in the settings ListView -- scroll until
      // it is on screen rather than guessing an offset.
      await tester.dragUntilVisible(
        find.text('Cloud backup'),
        find.byType(Scrollable).first,
        const Offset(0, -400),
      );
      await _settle(tester);
      await _capture(tester, key, '${out.path}/settings_cloud_offline.png');

      // Switch on: "Also keep a cloud copy" is the hybrid mode -- this is
      // what "connecting the hybrid" actually looks like in the product,
      // the same toggle every one of the twelve theye_pos products ships.
      await tester.tap(find.text('Also keep a cloud copy'));
      await _settle(tester);
      await tester.dragUntilVisible(
        find.text('Cloud backup'),
        find.byType(Scrollable).first,
        const Offset(0, -400),
      );
      await _settle(tester);
      await _capture(tester, key, '${out.path}/settings_cloud_hybrid.png');

      await db.close();
    });
  });
}

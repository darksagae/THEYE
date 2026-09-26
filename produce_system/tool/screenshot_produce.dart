// Screenshots of produce_system as it stands now -- sign-in (light and
// dark), the POE tab with a sheet seeded cell for cell from the yard's own
// Excel sheet, Offloading and Onloading for today, Trucks, Expenses, Loans
// and one trader's loan history, and Settings.
//
//   flutter test tool/screenshot_produce.dart
//
// Writes PNGs to build/screenshots/. A developer tool, not shipped code --
// same pattern as restaurant_manager/tool/screenshot_order_terminal.dart,
// whose font-loading and capture helpers this copies rather than imports
// (both are standalone scripts, not library code).
//
// Judge this tool by the PNGs it writes, not its exit code: google_fonts
// throws on an unawaited Future when it cannot fetch a family runtime
// fetching is off for, which reaches the zone's uncaught handler after every
// screenshot is already on disk.
// ignore_for_file: avoid_print, invalid_use_of_visible_for_testing_member

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:produce_system/config/produce_config.dart';
import 'package:produce_system/db/cloud_tables.dart';
import 'package:produce_system/db/ledgers.dart';
import 'package:produce_system/db/produce_database.dart';
// This product keeps its own Session and TabAccess; theye_pos exports a
// Session of its own, which is the one the sidebar does *not* read.
import 'package:produce_system/models/models.dart';
import 'package:produce_system/screens/home_screen.dart';
import 'package:produce_system/screens/loan_person_screen.dart';
import 'package:produce_system/screens/login_screen.dart';
import 'package:theye_pos/cloud.dart';
import 'package:theye_ui/theye_ui.dart';

/// A scratch directory standing in for path_provider's real answer -- this
/// tool never touches a real install, unlike tool/seed_demo.dart, which
/// deliberately writes into the real XDG data directory.
class _TempPathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  final String base;
  _TempPathProvider(this.base);

  @override
  Future<String?> getApplicationSupportPath() async => base;
  @override
  Future<String?> getApplicationDocumentsPath() async => base;
}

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
    theme: GlassLiquidTheme.materialTheme(brightness).copyWith(
      textTheme: GoogleFonts.poppinsTextTheme(
        brightness == Brightness.dark
            ? ThemeData.dark().textTheme
            : ThemeData.light().textTheme,
      ),
    ),
    home: Scaffold(
      body: RepaintBoundary(
        key: boundaryKey,
        child: Container(color: GlassLiquidTheme.currentBackground, child: home),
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

/// RobotoMono, which the shortcut bar's KeyCap sets its labels in.
Future<void> _loadMono() async {
  final matches = Directory('/root/.pub-cache/hosted/pub.dev')
      .listSync()
      .whereType<Directory>()
      .map(
        (d) => File(
          '${d.path}/extension/devtools/build/assets/packages/'
          'devtools_app_shared/fonts/Roboto_Mono/RobotoMono-Medium.ttf',
        ),
      )
      .where((f) => f.existsSync());
  if (matches.isEmpty) {
    print('RobotoMono not found -- shortcut key caps will render as blocks');
    return;
  }
  final bytes = matches.first.readAsBytesSync().buffer.asByteData();
  for (final family in ['RobotoMono_600', 'RobotoMono_regular']) {
    await (FontLoader(family)..addFont(Future.value(bytes))).load();
  }
}

Future<void> _loadAwesome() async {
  final roots = Directory('/root/.pub-cache/hosted/pub.dev')
      .listSync()
      .whereType<Directory>()
      .where((d) => d.path.contains('font_awesome_flutter-'));
  if (roots.isEmpty) {
    print('Font Awesome not found -- icons will render as boxes');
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

/// Pixels per logical pixel in the captured PNGs.
///
/// 1 for reading on screen; SHOT_SCALE=2 gives the ~300dpi plates the
/// magazine's spreads are made from without a second capture tool.
final double _scale =
    double.tryParse(Platform.environment['SHOT_SCALE'] ?? '') ?? 1.0;

Future<void> _capture(WidgetTester tester, GlobalKey key, String path) async {
  final boundary =
      key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: _scale);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(bytes!.buffer.asUint8List());
  print('wrote $path');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('produce_system, current code', (tester) async {
    final out = Directory('build/screenshots');
    if (!out.existsSync()) out.createSync(recursive: true);

    await tester.runAsync(() async {
      await _loadIcons();
      await _loadMono();
      await _loadAwesome();

      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final tmp = Directory.systemTemp.createTempSync('produce_shot_');
      PathProviderPlatform.instance = _TempPathProvider(tmp.path);

      // Same light-mode surface fix main.dart applies: neutralLight's
      // surfacePanel is a faint black wash, meant for glass floating over
      // imagery, not a plain light page -- left at the default it reads as
      // grey rather than a card.
      GlassLiquidTheme.configure(
        dark: GlassPalettes.neutralDark,
        light: GlassPalettes.neutralLight.copyWith(
          surfacePanel: Colors.white,
          surfaceSubtle: Colors.white,
          surfaceDialog: Colors.white,
          glassOverlay: Colors.white,
          surfaceChip: const Color(0xFFF3F4F6),
        ),
      );

      final p = ProduceConfig.instance.profile;
      p.companyName = 'Kasese Produce Buyers';
      p.addressLine = 'Plot 12, Nyamwamba Road, Kasese';
      p.phone1 = '+256 782 604 117';
      p.email = 'yard@kaseseproduce.ug';
      p.currency = 'UGX';
      p.bagThresholdKg = 150;
      p.payBelowThreshold = 1000;
      p.payAtOrAboveThreshold = 1500;
      p.setupComplete = true;
      final loginPhoto = File(
        '../docs/demo_photos/produce_system/login.jpg',
      );
      if (loginPhoto.existsSync()) {
        p.loginImagePath = await ProduceConfig.instance.importLoginImage(
          loginPhoto.path,
        );
      }
      await ProduceConfig.instance.save();

      final d = await ProduceDatabase.instance.db;

      // Mirrors main.dart's own wiring, so the Cloud backup panel reads the
      // same profile-backed getters the real app hands it -- this is the
      // actual hybrid wiring, not a stand-in for it.
      CloudSync.configure(
        database: () async => d,
        tables: cloudTables,
        portalUrl: () => ProduceConfig.instance.profile.portalUrl,
        token: () => ProduceConfig.instance.profile.cloudToken,
        machineId: () => ProduceConfig.instance.profile.machineId,
        enabled: () => ProduceConfig.instance.profile.usesCloud,
        siteId: () => ProduceConfig.instance.profile.branchId,
        siteName: () => ProduceConfig.instance.profile.branchName,
      );

      final work = <(String, String, String, String, String, double, int)>[
        ('offloading', 'UAX 442K', 'Bwera Farmers Group',
            'Kasese Produce Buyers', 'Maize', 1150, 42),
        ('offloading', 'UBB 019L', 'Mpondwe Cooperative',
            'Kasese Produce Buyers', 'Beans', 2600, 36),
        ('offloading', 'UAP 771C', 'Rukoki Growers',
            'Kasese Produce Buyers', 'Maize', 1180, 55),
        ('onloading', 'UBD 556F', 'Kasese Produce Buyers',
            'Mukwano Industries', 'Maize', 1400, 60),
        ('onloading', 'UAT 123B', 'Kasese Produce Buyers',
            'Aponye Uganda', 'Beans', 3100, 44),
        ('offloading', 'UAY 905N', 'Kyarumba Farmers',
            'Kasese Produce Buyers', 'Maize', 1120, 31),
      ];
      final now = DateTime.now();
      for (var i = 0; i < work.length; i++) {
        final (kind, plate, seller, buyer, commodity, price, bagCount) =
            work[i];
        final open = i == work.length - 1;
        final started = now.subtract(Duration(days: work.length - i, hours: 3));
        final truckId = await d.insert('trucks', {
          'kind': kind,
          'truck_plate': plate,
          'seller': seller,
          'buyer': buyer,
          'commodity': commodity,
          'buying_price_per_kg': price,
          'operator': 'manager',
          'started_at': started.toIso8601String(),
          'registered_at': open
              ? null
              : started.add(const Duration(hours: 2)).toIso8601String(),
          'status': open ? 'open' : 'registered',
        });
        for (var pos = 1; pos <= bagCount; pos++) {
          final kg = 120 + (pos * 37 % 60);
          await d.insert('bag_weights', {
            'truck_id': truckId,
            'position': pos,
            'kg': kg.toDouble(),
          });
        }
      }

      // A morning at the POE, saved through the same Ledgers calls the
      // screens make. KATO and MUHINDO were advanced money to buy for the
      // yard; their goods settle it as they are saved. JUDE YELLOW is left
      // open -- exactly as the yard's Excel sheet has it, 2157 kg at 2900 --
      // and matches JUDE's loan by name.
      await Ledgers.giveLoan(d,
          person: 'JUDE', amount: 2000000, operator: 'manager',
          note: 'to buy yellow beans in Bwera');
      await Ledgers.giveLoan(d,
          person: 'KATO', amount: 3500000, operator: 'manager',
          note: 'maize from Kisinga');
      await Ledgers.giveLoan(d,
          person: 'MUHINDO', amount: 1000000, operator: 'manager');
      // The other way round: the yard took money from SSALI and pays him
      // back in produce out of the store.
      await Ledgers.giveLoan(d,
          person: 'SSALI', amount: 5000000, operator: 'manager',
          side: LoanSide.borrowed, note: 'cash for the season');

      Future<int> poeSheet(String name, List<double> kg, double price,
          {FiledAs? filed, String? trader, LoanSide side = LoanSide.lent}) async {
        final id = await Ledgers.activeSheet(d,
            operator: 'manager', laborPerBag: 1500);
        await d.update('poe_sheets', {'name': name, 'price_per_kg': price},
            where: 'id = ?', whereArgs: [id]);
        for (var i = 0; i < kg.length; i++) {
          await d.insert('poe_bags', {'sheet_id': id, 'position': i, 'kg': kg[i]});
        }
        if (filed != null) {
          await Ledgers.saveSheet(d,
              sheetId: id,
              filedAs: filed,
              operator: 'manager',
              trader: trader,
              side: side);
        }
        return id;
      }

      await poeSheet('MUHINDO BEANS', [
        98, 104, 111, 97, 102, 108, 99, 101, //
      ], 3400, filed: FiledAs.offloading, trader: 'MUHINDO');
      await poeSheet('KATO MAIZE', [
        151, 149, 160, 147, 158, 152, 149, 155, 150, 146, 161, 153, //
      ], 1150, filed: FiledAs.offloading, trader: 'KATO');
      await poeSheet('SSALI MAIZE', [
        148, 152, 139, 144, 151, 147, 143, //
      ], 1200, filed: FiledAs.onloading, trader: 'SSALI',
          side: LoanSide.borrowed);
      await poeSheet('KABUGHO SOYA', [
        132, 128, 141, 137, 129, 133, //
      ], 2200, filed: FiledAs.onloading);
      await poeSheet('BWAMBALE G-NUTS', [
        88, 92, 90, 86, //
      ], 4800, filed: FiledAs.pending);
      await poeSheet('JUDE YELLOW', [
        145, 115, 156, 154, 123, //
        134, 133, 129, 178, 134, //
        142, 156, 154, 137, 167, //
      ], 2900);

      final spentAt = DateTime(now.year, now.month, now.day, 8, 40);
      for (final (what, amount, minutes) in [
        ('Fuel for the lorry', 80000.0, 0),
        ('Lunch for the loaders', 45000.0, 210),
        ('Scale calibration', 30000.0, 260),
      ]) {
        await d.insert('expenses', {
          'description': what,
          'amount': amount,
          'operator': 'manager',
          'at': spentAt.add(Duration(minutes: minutes)).toIso8601String(),
        });
      }

      Session.instance
        ..username = 'manager'
        ..role = 'manager';

      tester.view.physicalSize = const Size(1720, 1080);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // --------------------------------------------------------- sign-in
      for (final brightness in [Brightness.light, Brightness.dark]) {
        GlassLiquidTheme.applyBrightness(brightness);
        final key = GlobalKey();
        await tester.pumpWidget(
          _app(const LoginScreen(), boundaryKey: key, brightness: brightness),
        );
        await _settle(tester);
        final suffix = brightness == Brightness.dark ? 'dark' : 'light';
        await _capture(tester, key, '${out.path}/produce_login_$suffix.png');
      }

      // ------------------------------------------------------------ the tabs
      //
      // Light, not dark: BackdropFilter's glass panels are designed to blur
      // a rich backdrop, and a flat LinearGradient behind them in a still
      // capture (no live scene to blur) renders the dark palette's text and
      // borders at much lower contrast than they read in the running app.
      // Light's near-white panels have no such dependency on what is behind
      // them.
      GlassLiquidTheme.applyBrightness(Brightness.light);
      final homeKey = GlobalKey();
      await tester.pumpWidget(
        _app(
          const HomeScreen(),
          boundaryKey: homeKey,
          brightness: Brightness.light,
        ),
      );
      await _settle(tester);
      await _capture(tester, homeKey, '${out.path}/produce_poe.png');

      for (final (tab, file) in [
        ('Offloading', 'produce_offloading'),
        ('Onloading', 'produce_onloading'),
        ('Trucks', 'produce_trucks'),
        ('Expenses & Loans', 'produce_expenses'),
      ]) {
        await tester.tap(find.text(tab).first);
        await _settle(tester);
        await _capture(tester, homeKey, '${out.path}/$file.png');
      }
      await tester.tap(find.text('Loans'));
      await _settle(tester);
      await _capture(tester, homeKey, '${out.path}/produce_loans.png');

      await tester.tap(find.text('We borrowed'));
      await _settle(tester);
      await _capture(tester, homeKey, '${out.path}/produce_loans_borrowed.png');

      await tester.tap(find.text('Settings').first);
      await _settle(tester);
      await _capture(tester, homeKey, '${out.path}/produce_settings.png');

      // ----------------------------------------------- Cloud backup, both
      // states -- offline (the default every install starts at) and hybrid
      // (mode = both, with a portal address typed in and a machine linked).
      await tester.dragUntilVisible(
        find.text('Cloud backup'),
        find.byType(Scrollable).first,
        const Offset(0, -400),
      );
      await _settle(tester);
      await _capture(tester, homeKey, '${out.path}/produce_cloud_offline.png');

      await tester.tap(find.text('Also keep a cloud copy'));
      await _settle(tester);
      await tester.dragUntilVisible(
        find.text('Cloud backup'),
        find.byType(Scrollable).first,
        const Offset(0, -400),
      );
      await _settle(tester);
      // A realistic linked state, set directly rather than through a real
      // network bind -- the field the live demo tools exercise for real.
      ProduceConfig.instance.profile
        ..portalUrl = 'https://kasese.7void.uk'
        ..branchName = 'Kasese Yard'
        ..branchId = 'kasese-yard'
        ..machineId = 'kasese-yard-demo01'
        ..cloudToken = 'demo-token';
      await ProduceConfig.instance.save();
      final hybridKey = GlobalKey();
      await tester.pumpWidget(
        _app(
          const HomeScreen(key: ValueKey('hybrid')),
          boundaryKey: hybridKey,
          brightness: Brightness.light,
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('Settings').first);
      await _settle(tester);
      await tester.dragUntilVisible(
        find.text('Cloud backup'),
        find.byType(Scrollable).first,
        const Offset(0, -400),
      );
      await _settle(tester);
      await _capture(tester, hybridKey, '${out.path}/produce_cloud_hybrid.png');

      // The same yard as a staff member sees it: POE, and the one tab the
      // manager granted. No loans anywhere, and no loan picker on the sheet.
      Session.instance
        ..username = 'aisha'
        ..role = 'staff'
        ..tabs = TabAccess.parse('offloading');
      final staffKey = GlobalKey();
      await tester.pumpWidget(
        _app(
          const HomeScreen(key: ValueKey('staff')),
          boundaryKey: staffKey,
          brightness: Brightness.light,
        ),
      );
      await _settle(tester);
      await _capture(tester, staffKey, '${out.path}/produce_staff_poe.png');
      Session.instance
        ..username = 'manager'
        ..role = 'manager'
        ..tabs = {};

      // Pumped on its own: opened from the list it is a pushed route, drawn
      // outside the home screen's capture boundary.
      final loanKey = GlobalKey();
      await tester.pumpWidget(
        _app(
          const LoanPersonScreen(person: 'KATO'),
          boundaryKey: loanKey,
          brightness: Brightness.light,
        ),
      );
      await _settle(tester);
      await _capture(tester, loanKey, '${out.path}/produce_loan_kato.png');

      await d.close();
    });
  });
}

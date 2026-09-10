// Screenshots of the Order Terminal restructure -- the ticket as a card
// instead of a pane, the ticket detail screen it opens onto, the picture
// grid at each tile size, and the new Settings section.
//
//   flutter test tool/screenshot_order_terminal.dart
//
// Writes PNGs to build/screenshots/. A developer tool, not shipped code --
// see tool/render_bill.dart and secondary_manager/tool/seed_demo.dart for
// the same pattern used elsewhere in this repo.
//
// It exits non-zero on a good run, and the four PNGs are still correct.
// google_fonts throws when it cannot fetch RobotoMono, which runtime
// fetching being off guarantees; _loadMono below registers the font itself
// so the key caps render properly regardless. The throw arrives on an
// unawaited Future, so it reaches the zone's uncaught handler rather than
// FlutterError.onError or takeException, and a widget test cannot silence
// that without stubbing the whole asset bundle. Judge this tool by the
// PNGs, not the exit code.
// ignore_for_file: avoid_print

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:restaurant_manager/db/restaurant_manager_database.dart';
import 'package:restaurant_manager/screens/home.dart';
import 'package:restaurant_manager/screens/menu_display_section.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

Widget _app(
  Widget home, {
  required GlobalKey boundaryKey,
  Brightness brightness = Brightness.dark,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: GlassLiquidTheme.materialTheme(brightness),
  home: Scaffold(
    // The page colour goes inside the boundary, not outside it. The Scaffold
    // paints its own background behind the boundary, so a capture taken at
    // the boundary came back transparent -- and every screenshot then showed
    // text and glass built for a dark page sitting on white.
    body: RepaintBoundary(
      key: boundaryKey,
      child: Container(color: GlassLiquidTheme.currentBackground, child: home),
    ),
  ),
);

/// The real Material icon font, so icons are icons and not tofu boxes.
///
/// flutter_test swaps in a test font that has no glyphs, which turns every
/// Icon in a screenshot into an empty square -- easy to misread as the icon
/// having gone missing from the screen.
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

/// RobotoMono, which the shortcut bar sets its key caps in.
///
/// google_fonts fetches this at runtime in the real app and caches it, but
/// runtime fetching is off here (it would hang the test), so the key caps
/// fall back to the glyphless test font and every F-key renders as a solid
/// white block -- which also widens the cap enough to ellipsize the label
/// beside it. A real copy ships inside the pub cache; borrowing it is a
/// screenshot-fidelity measure and touches nothing the product ships.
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
  // Registered under the family the *TextStyle* carries, which is not the
  // asset name the fetch error quotes: google_fonts styles resolve to
  // '<family>_<variant>' (RobotoMono_600 for the w600 the key caps ask
  // for), while the missing-asset message names RobotoMono-SemiBold. Load
  // the former and the caps render even though the fetch still complains.
  for (final family in ['RobotoMono_600', 'RobotoMono_regular']) {
    await (FontLoader(family)..addFont(Future.value(bytes))).load();
  }
}

/// Font Awesome, which the tab rail draws every one of its icons from.
///
/// The Material font alone is not enough: PosShell's tabs are
/// FontAwesomeIcons, so loading only MaterialIcons left the whole rail --
/// nine icons, one per section -- as empty squares while the header and the
/// buttons beside them came out fine, which reads as the rail having lost
/// its icons rather than the test having lost a font.
///
/// The families carry a fontPackage, so Flutter resolves them prefixed; the
/// FontLoader has to be given the prefixed name or the glyphs never match.
Future<void> _loadAwesome() async {
  final roots = Directory('/root/.pub-cache/hosted/pub.dev')
      .listSync()
      .whereType<Directory>()
      .where((d) => d.path.contains('font_awesome_flutter-'));
  if (roots.isEmpty) {
    print('Font Awesome not found -- the tab icons will render as boxes');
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
  // Two different clocks have to be waited on here, and each needs its own
  // kind of wait. The database Futures _load() awaits run on real time, so
  // only a real delay lets them finish; the widgets' entrance and hover
  // animations run on the fake frame clock, which only pump(duration)
  // advances. Waiting on just one leaves the other mid-flight -- a real
  // delay alone caught every animation frozen part-way, which is what made
  // the first round of these screenshots look half-faded.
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
  // Mandatory: without it every GoogleFonts.poppins call in this tree
  // reaches for the network and the test hangs rather than fails -- see
  // shared/theye_ui/test/glass_gallery_golden_test.dart, which hit the
  // same thing first.
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('order terminal, ticket detail and menu display', (tester) async {
    final out = Directory('build/screenshots');
    if (!out.existsSync()) out.createSync(recursive: true);

    // Everything below does real I/O -- sqlite over FFI, real files -- which
    // needs the real event loop rather than the fake clock pump() drives.
    // Without this, OrderTerminalScreen's own database read (kicked off,
    // unawaited, from initState) never gets a reply and the test hangs
    // rather than fails; see the note on tester.runAsync in flutter_test.
    await tester.runAsync(() async {
      await _loadIcons();
      await _loadMono();
      await _loadAwesome();
      // Every GlassLiquidTheme.textPrimary / surface* getter reads a single
      // static palette, and it defaults to neutralDark regardless of what
      // materialTheme() is handed. Left unset, this rendered the dark
      // dark-theme text and near-transparent surfaces onto a light
      // palette's own text and surfaces onto a light scaffold -- the
      // washed-out, barely-there screens of the first run.
      GlassLiquidTheme.applyBrightness(Brightness.dark);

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

      // Real photographs, not coloured placeholders: the whole argument for
      // a picture-led grid is that a waiter recognises the dish by sight, and
      // a gradient with the name written on it proves nothing about that.
      // They are CC0 and public-domain shots from Wikimedia Commons, listed
      // in sample_photos/SOURCES.txt.
      const dishes = [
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
      await db.addLine(orderId: order.orderId, menuItemId: menuIds[19]);

      tester.view.physicalSize = const Size(1720, 940);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // ----------------------------------------------------- 1. the terminal
      //
      // The whole shell, not the bare screen. RestaurantHome is what a
      // person actually launches: PosShell draws the tab rail down the left
      // and Tally's shortcut bar down the right, and a screenshot of
      // OrderTerminalScreen on its own cuts off both -- which reads as a
      // product missing its navigation rather than a screenshot missing its
      // frame.
      final terminalKey = GlobalKey();
      await tester.pumpWidget(
        _app(const RestaurantHome(), boundaryKey: terminalKey),
      );
      await _settle(tester);

      // The seed opened the order straight through the database, the way a
      // fresh boot leaves every ticket: listed, but none of them selected.
      // A person picks a ticket off that list before the summary card (and
      // its receipt_long icon) exists at all -- do the same here.
      await tester.tap(find.text(order.ticketNo));
      await _settle(tester);
      await _capture(tester, terminalKey, '${out.path}/order_terminal.png');

      // ------------------------------------------------ 2. the card's faces
      //
      // Picking the ticket already switched the card to it, so this shot is
      // the Ticket face. Then swap to Pay, which is the whole point of the
      // card: same place on screen, different half of the job.
      await _capture(tester, terminalKey, '${out.path}/ticket_detail.png');

      await tester.tap(find.text('Pay'));
      await _settle(tester);
      await _capture(tester, terminalKey, '${out.path}/ticket_pay.png');
      await tester.tap(find.text('Ticket'));
      await _settle(tester);

      // ------------------------------------------------------ 3. the hover
      //
      // Buttons carry no colour of their own now, so hover is what tells one
      // apart under the pointer -- and a still screenshot is the one place
      // that never shows up unless it is asked for.
      await tester.tap(find.text('Ticket'));
      await _settle(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(find.text('Send to kitchen')));
      await _settle(tester);
      await _capture(tester, terminalKey, '${out.path}/hover_button.png');
      await mouse.moveTo(Offset.zero);
      await _settle(tester);

      // Back to the terminal, and switch the grid to Large tiles -- read
      // once, in initState, so this needs a fresh screen rather than a live
      // toggle.
      await db.setMenuTileSize('large');
      final largeKey = GlobalKey();
      await tester.pumpWidget(
        _app(const RestaurantHome(), boundaryKey: largeKey),
      );
      await _settle(tester);
      await _capture(tester, largeKey, '${out.path}/order_terminal_large.png');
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

      // ------------------------------------------------- 5. the light theme
      //
      // Both halves have to move together: materialTheme() paints the
      // scaffold from the palette it is handed, while every
      // GlassLiquidTheme.textPrimary / surface* getter reads the static
      // palette applyBrightness sets. Change one without the other and the
      // page is one theme's text on the other theme's ground -- which is
      // exactly how the first round of these screenshots went wrong.
      GlassLiquidTheme.applyBrightness(Brightness.light);
      await db.setMenuTileSize('comfortable');

      tester.view.physicalSize = const Size(1720, 940);
      final lightKey = GlobalKey();
      await tester.pumpWidget(
        _app(
          const RestaurantHome(),
          boundaryKey: lightKey,
          brightness: Brightness.light,
        ),
      );
      await _settle(tester);
      await tester.tap(find.text(order.ticketNo));
      await _settle(tester);
      await _capture(tester, lightKey, '${out.path}/light_terminal.png');

      await tester.tap(find.text('Pay'));
      await _settle(tester);
      await _capture(tester, lightKey, '${out.path}/light_pay.png');

      GlassLiquidTheme.applyBrightness(Brightness.dark);

      await db.close();
    });
  });
}

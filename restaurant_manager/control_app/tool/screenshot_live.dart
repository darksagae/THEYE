// Signs in to the real portal (portal.theye.7void.uk) with the manager
// account, over a real HTTPS connection, and screenshots the Dashboard and
// Orders tabs showing whatever the till has actually pushed there. No mock
// data and no mock server -- see tool/live_demo_seed_and_push.dart in the
// main restaurant_manager package for the till side of this same demo.
//
//   PORTAL_USER=... PORTAL_PASS=... flutter test tool/screenshot_live.dart
//
// Writes PNGs to build/screenshots/. A one-off demo tool, not shipped code.
// ignore_for_file: avoid_print, depend_on_referenced_packages
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:io';
import 'dart:ui' as ui;

import 'package:control_core/control_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:restaurant_control/screens/home_screen.dart';

/// The real Material icon font, so the sidebar/tile icons are icons and not
/// tofu boxes -- flutter_test's default test font has no glyphs at all.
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

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await Future<void>.delayed(const Duration(milliseconds: 500));
  await tester.pump();
  await Future<void>.delayed(const Duration(milliseconds: 500));
  await tester.pump();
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
  // Same reason as the till's own live-demo tool: flutter_test's mocked
  // HttpOverrides answers every request with a bare 400 unless dropped.
  HttpOverrides.global = null;
  // Unlike the other screenshot tools in this repo, this one leaves runtime
  // fetching ON: control_core's theme builds its whole TextTheme from
  // GoogleFonts.poppinsTextTheme(), which needs a different font weight per
  // Material text style (bodyMedium, titleMedium, headlineSmall, ...) --
  // registering every one of those by hand the way the other tools pin a
  // single RobotoMono weight is brittle and easy to leave incomplete. Real
  // networking is already on for the portal calls below, so this fetches
  // from Google's real CDN over that same path -- exactly what the shipped
  // app does on its own first run.
  // AppBranding.load() and LoginScreen's own field controller both read
  // SharedPreferences, which has no platform channel under flutter_test
  // unless seeded like this -- an empty store just means "no saved portal
  // address yet", which is fine: the field falls back to the compiled-in
  // default (portal.theye.7void.uk).
  SharedPreferences.setMockInitialValues({});

  testWidgets('sign in for real and screenshot the live data', (
    tester,
  ) async {
    final out = Directory('build/screenshots');
    if (!out.existsSync()) out.createSync(recursive: true);

    await tester.runAsync(() async {
      final user = Platform.environment['PORTAL_USER'];
      final pass = Platform.environment['PORTAL_PASS'];
      if (user == null || pass == null) {
        throw StateError('Set PORTAL_USER and PORTAL_PASS.');
      }

      await AppBranding.load();
      await _loadIcons();

      // The boundary has to sit *outside* the MaterialApp/Navigator, not
      // around the LoginScreen itself: a successful sign-in calls
      // Navigator.pushReplacement, which swaps LoginScreen out for
      // widget.home entirely -- a boundary scoped to the login screen would
      // have nothing left to capture from after that push.
      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              scaffoldBackgroundColor: const Color(0xFF0E1116),
              textTheme: GoogleFonts.poppinsTextTheme(ThemeData.dark().textTheme),
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFF4DA3FF),
                brightness: Brightness.dark,
              ),
              useMaterial3: true,
            ),
            home: LoginScreen(
              product: 'Restaurant',
              home: (_) => const HomeScreen(),
            ),
          ),
        ),
      );
      await _settle(tester);

      // Three TextFields in document order: portal URL (pre-filled), manager
      // username, password.
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(1), user);
      await tester.enterText(fields.at(2), pass);
      await _settle(tester);

      print('-- signing in to the real portal as $user --');
      await tester.tap(find.text('Sign in'));
      await _settle(tester);
      await Future<void>.delayed(const Duration(seconds: 2));
      await tester.pump();
      await _settle(tester);

      final errorFinder = find.byWidgetPredicate(
        (w) => w is Text && w.style?.color == Colors.redAccent,
      );
      if (tester.any(errorFinder)) {
        final errText = tester.widget<Text>(errorFinder).data;
        print('-- LOGIN ERROR: $errText --');
      } else {
        print('-- signed in, on the Dashboard tab --');
      }

      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await _settle(tester);
      await _capture(tester, boundaryKey, '${out.path}/live_control_dashboard.png');

      final ordersTab = find.text('Orders');
      if (tester.any(ordersTab)) {
        await tester.tap(ordersTab.first);
        await _settle(tester);
        await Future<void>.delayed(const Duration(seconds: 1));
        await tester.pump();
        await _capture(tester, boundaryKey, '${out.path}/live_control_orders.png');
      } else {
        print('-- Orders tab not found (still on login?) --');
      }
    });
  });
}

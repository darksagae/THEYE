import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

void main() {
  setUpAll(() {
    // Tests must never reach for the network. Without this, GoogleFonts tries
    // to fetch Poppins at runtime and the widget tests hang or warn.
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  tearDown(GlassLiquidTheme.resetToDefault);

  group('GlassLiquidTheme.updateBackgroundColors', () {
    // This is the important one. The argument names do not match the field
    // names, which reads like a bug and has already been reported as one. It
    // is not: the three arguments map onto the page background plus the two
    // stops of the glass gradient. "Fixing" it silently restyles every screen
    // in every product. These tests exist to make that break loudly instead.
    test('primary sets the page background', () {
      GlassLiquidTheme.updateBackgroundColors(primary: const Color(0xFF112233));
      expect(GlassLiquidTheme.currentBackground, const Color(0xFF112233));
    });

    test('secondary sets the first glass gradient stop', () {
      GlassLiquidTheme.updateBackgroundColors(
        secondary: const Color(0xFF445566),
      );
      expect(GlassLiquidTheme.glassPrimary, const Color(0xFF445566));
    });

    test('accent sets the second glass gradient stop', () {
      GlassLiquidTheme.updateBackgroundColors(accent: const Color(0xFF778899));
      expect(GlassLiquidTheme.glassSecondary, const Color(0xFF778899));
    });

    test('leaves glassAccent alone, which car sales depends on', () {
      // The old name for this test said nothing reads glassAccent. That was
      // true of this package and false of the suite: car_sales_system reads it
      // five times, and because it is never assigned here, its buttons and
      // ColorScheme.primary stay charcoal whatever preset is chosen. The
      // pinning is load-bearing, not an oversight.

      const before = Color(0xFF3A3A3A);
      GlassLiquidTheme.updateBackgroundColors(
        primary: const Color(0xFF000001),
        secondary: const Color(0xFF000002),
        accent: const Color(0xFF000003),
      );
      expect(GlassLiquidTheme.glassAccent, before);
    });

    test('a null argument leaves its slot untouched', () {
      GlassLiquidTheme.updateBackgroundColors(primary: const Color(0xFFAABBCC));
      GlassLiquidTheme.updateBackgroundColors(secondary: const Color(0xFF010203));
      expect(GlassLiquidTheme.currentBackground, const Color(0xFFAABBCC));
    });

    test('resetToDefault restores every slot', () {
      GlassLiquidTheme.updateBackgroundColors(
        primary: const Color(0xFF000001),
        secondary: const Color(0xFF000002),
        accent: const Color(0xFF000003),
      );
      GlassLiquidTheme.resetToDefault();
      expect(GlassLiquidTheme.currentBackground, const Color(0xFF0A0A0A));
      expect(GlassLiquidTheme.glassPrimary, const Color(0xFF1C1C1C));
      expect(GlassLiquidTheme.glassSecondary, const Color(0xFF2A2A2A));
    });
  });

  group('CompanyLogo', () {
    Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

    testWidgets('falls back to initials when the operator has no logo', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          CompanyLogo(
            loadBytes: () async => null,
            initials: 'MB',
            width: 48,
            height: 48,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('MB'), findsOneWidget);
    });

    testWidgets('never substitutes a bundled image', (tester) async {
      // The white-label rule: no logo means initials, never some other
      // company's artwork baked into the build.
      await tester.pumpWidget(
        host(CompanyLogo(loadBytes: () async => null, initials: 'MB')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('shows a glyph when even the name is blank', (tester) async {
      await tester.pumpWidget(
        host(
          CompanyLogo(
            loadBytes: () async => null,
            fallbackIcon: Icons.movie_rounded,
            width: 40,
            height: 40,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.movie_rounded), findsOneWidget);
    });

    testWidgets('an explicit placeholder wins', (tester) async {
      await tester.pumpWidget(
        host(
          CompanyLogo(
            loadBytes: () async => null,
            initials: 'MB',
            placeholder: const Text('custom'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('custom'), findsOneWidget);
      expect(find.text('MB'), findsNothing);
    });
  });

  group('GlassHeader', () {
    Future<void> pumpAt(WidgetTester tester, double width) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GlassHeader(
              icon: Icons.list,
              title: 'Box Office',
              pill: '12',
              actions: const [Text('act-a'), Text('act-b')],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('renders title, pill and actions when wide', (tester) async {
      await pumpAt(tester, 1400);
      expect(find.text('Box Office'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('act-a'), findsOneWidget);
      expect(find.text('act-b'), findsOneWidget);
    });

    testWidgets('keeps everything visible when narrow', (tester) async {
      // The reason this version was taken over the other products' copies:
      // under 1100px the actions move to their own row instead of overflowing.
      await pumpAt(tester, 800);
      expect(find.text('Box Office'), findsOneWidget);
      expect(find.text('act-a'), findsOneWidget);
      expect(find.text('act-b'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

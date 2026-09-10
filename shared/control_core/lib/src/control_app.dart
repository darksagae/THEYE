import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_branding.dart';
import 'login_screen.dart';

/// Starts a control app.
///
/// A product's `main.dart` is now one call. Everything the twelve share —
/// loading the saved portal address and company name, the dark theme they all
/// wear, the sign-in screen — lives here; what a product supplies is its name
/// and its first screen.
///
///     void main() => runControlApp(
///           product: 'Pharmacy',
///           home: (_) => const HomeTabScreen(),
///         );
Future<void> runControlApp({
  required String product,
  required WidgetBuilder home,
  ControlTheme theme = ControlTheme.slate,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppBranding.load();
  runApp(ControlCenterApp(product: product, home: home, theme: theme));
}

/// The two looks the control apps ship.
///
/// `slate` is what nine of them wear. `paper` is the light treatment the
/// pharmacy's control app has always had; keeping it as a named option is what
/// stops it being "fixed" into line by somebody tidying up, and what stops the
/// other eleven from having to carry a copy of the theme to differ from.
enum ControlTheme { slate, paper }

class ControlCenterApp extends StatelessWidget {
  const ControlCenterApp({
    super.key,
    required this.product,
    required this.home,
    this.theme = ControlTheme.slate,
  });

  final String product;
  final WidgetBuilder home;
  final ControlTheme theme;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      // The company, not the product: an owner running two THEYE products sees
      // which business each window belongs to, which is the ambiguity that
      // actually bites. The product name is on the sign-in card.
      title: '${AppBranding.companyName} Control',
      debugShowCheckedModeBanner: false,
      theme: theme == ControlTheme.paper ? _paper() : _slate(),
      home: LoginScreen(home: home, product: product),
    );
  }

  // Material 3 derives FilledButton's colors from the seed
  // (colorScheme.primary / onPrimary) rather than the seed itself, and for
  // both palettes below that derivation lands on two close tones of the
  // same colour -- pale blue text on a paler blue fill in `slate`, a
  // similar near-miss in `paper`. Algorithmically contrast-checked, hard to
  // actually read at a glance: the same lesson every product's own "Sign
  // In" button already needed, applied here once so it covers "Sign in" on
  // all twelve control apps' login screens and every other FilledButton in
  // control_core, rather than fixing them one login screen at a time.
  static final _slateFilledButton = FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: const Color(0xFF4DA3FF),
      foregroundColor: Colors.white,
    ),
  );

  static final _paperFilledButton = FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: const Color(0xFF1E293B),
      foregroundColor: Colors.white,
    ),
  );

  ThemeData _slate() => ThemeData(
        scaffoldBackgroundColor: const Color(0xFF0E1116),
        textTheme: GoogleFonts.poppinsTextTheme(ThemeData.dark().textTheme),
        colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF4DA3FF), brightness: Brightness.dark),
        filledButtonTheme: _slateFilledButton,
        useMaterial3: true,
      );

  ThemeData _paper() => ThemeData(
        scaffoldBackgroundColor: const Color(0xFFF5F7FA),
        textTheme: GoogleFonts.poppinsTextTheme(ThemeData.light().textTheme),
        colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF1E293B), brightness: Brightness.light),
        filledButtonTheme: _paperFilledButton,
        useMaterial3: true,
      );
}

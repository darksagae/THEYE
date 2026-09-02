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

  ThemeData _slate() => ThemeData(
        scaffoldBackgroundColor: const Color(0xFF0E1116),
        textTheme: GoogleFonts.poppinsTextTheme(ThemeData.dark().textTheme),
        colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF4DA3FF), brightness: Brightness.dark),
        useMaterial3: true,
      );

  ThemeData _paper() => ThemeData(
        scaffoldBackgroundColor: const Color(0xFFF5F7FA),
        textTheme: GoogleFonts.poppinsTextTheme(ThemeData.light().textTheme),
        colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF1E293B), brightness: Brightness.light),
        useMaterial3: true,
      );
}

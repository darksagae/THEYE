import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:window_manager/window_manager.dart';
import 'package:theye_ui/theye_ui.dart';


import 'config/produce_config.dart';
import 'screens/login_screen.dart';
import 'screens/setup_wizard_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  await windowManager.ensureInitialized();
  windowManager.waitUntilReadyToShow(
    const WindowOptions(
      size: Size(1400, 900),
      center: true,
      backgroundColor: Colors.transparent,
      skipTaskbar: false,
    ),
    () async {
      await windowManager.show();
      await windowManager.focus();
    },
  );
  final setupDone = await ProduceConfig.instance.load();
  runApp(ProduceSystemApp(setupComplete: setupDone));
}

class ProduceSystemApp extends StatelessWidget {
  final bool setupComplete;
  const ProduceSystemApp({super.key, required this.setupComplete});

  /// The shared theme plus this product's own Poppins text theme.
  ThemeData _material(Brightness brightness) {
    final base = GlassLiquidTheme.materialTheme(brightness);
    return base.copyWith(
      textTheme: GoogleFonts.poppinsTextTheme(
        brightness == Brightness.dark
            ? ThemeData.dark().textTheme
            : ThemeData.light().textTheme,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider()..loadFromPrefs(),
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) => MaterialApp(
          title: ProduceConfig.instance.profile.companyName.isEmpty
              ? 'THEYE Produce System'
              : ProduceConfig.instance.profile.companyName,
          debugShowCheckedModeBanner: false,
          theme: _material(Brightness.light),
          darkTheme: _material(Brightness.dark),
          // Resolved here rather than handed ThemeMode.system, which Flutter
          // would resolve for itself: two answers to one question shows up as
          // Material widgets in one brightness and glass panels in the other.
          themeMode: theme.isDark ? ThemeMode.dark : ThemeMode.light,
          home: setupComplete
              ? const LoginScreen()
              : const SetupWizardScreen(),
        ),
      ),
    );
  }
}

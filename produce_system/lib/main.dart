import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:window_manager/window_manager.dart';

import 'widgets/window_chrome.dart';

import 'config/produce_config.dart';
import 'screens/login_screen.dart';
import 'screens/setup_wizard_screen.dart';
import 'theme/glass_liquid_theme.dart';
import 'theme/theme_provider.dart';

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
      titleBarStyle: TitleBarStyle.hidden,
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

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider()..loadFromPrefs(),
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) => MaterialApp(
          // Custom title bar: main() hides the OS one, so the window
          // buttons must come from us, on every screen.
          builder: (context, child) => WindowChrome(child: child),
          title: ProduceConfig.instance.profile.companyName.isEmpty
              ? 'THEYE Produce System'
              : ProduceConfig.instance.profile.companyName,
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            scaffoldBackgroundColor: GlassLiquidTheme.currentBackground,
            textTheme:
                GoogleFonts.poppinsTextTheme(ThemeData.dark().textTheme),
            colorScheme: ColorScheme.fromSeed(
                seedColor: GlassLiquidTheme.accentBlue,
                brightness: Brightness.dark),
            useMaterial3: true,
          ),
          home: setupComplete
              ? const LoginScreen()
              : const SetupWizardScreen(),
        ),
      ),
    );
  }
}

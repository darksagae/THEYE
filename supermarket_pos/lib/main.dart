import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:window_manager/window_manager.dart';

import 'config/pos_config.dart';
import 'config/theye_storage.dart';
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
  // Bring forward any data left in the old hidden app-support folder before
  // anything reads from C:\Users\Public\Theye (or ~/Theye).
  await TheyeStorage.adoptLegacyData('supermarket_pos.db');
  final setupDone = await PosConfig.instance.load();
  runApp(AgriPosApp(setupComplete: setupDone));
}

class AgriPosApp extends StatelessWidget {
  final bool setupComplete;
  const AgriPosApp({super.key, required this.setupComplete});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider()..loadFromPrefs(),
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) => MaterialApp(
          title: PosConfig.instance.profile.companyName.isEmpty
              ? 'THEYE Supermarket POS'
              : PosConfig.instance.profile.companyName,
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            scaffoldBackgroundColor: GlassLiquidTheme.currentBackground,
            textTheme: GoogleFonts.poppinsTextTheme(ThemeData.dark().textTheme),
            // Neutral scheme: seeding from accentBlue made M3 surfaceTint /
            // InkSparkle / Card overlays go blue on press (2nd–3rd tap).
            // Keep surfaces on the same glass language as Home nav cards.
            colorScheme: const ColorScheme.dark(
              primary: Colors.white,
              onPrimary: Colors.black,
              secondary: Color(0xFFE2E8F0),
              onSecondary: Colors.black,
              surface: Color(0xFF12141C),
              onSurface: Colors.white,
              error: Color(0xFFEF4444),
              onError: Colors.white,
              surfaceContainerHighest: Color(0xFF1A1A2E),
              surfaceTint: Colors.transparent,
            ),
            splashColor: Colors.white.withOpacity(0.10),
            highlightColor: Colors.white.withOpacity(0.06),
            hoverColor: Colors.white.withOpacity(0.06),
            focusColor: Colors.white.withOpacity(0.08),
            splashFactory: InkRipple.splashFactory,
            dialogTheme: const DialogThemeData(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              elevation: 0,
            ),
            cardTheme: CardThemeData(
              color: Colors.white.withOpacity(0.08),
              surfaceTintColor: Colors.transparent,
              shadowColor: Colors.black45,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: Colors.white.withOpacity(0.25)),
              ),
            ),
            bottomSheetTheme: BottomSheetThemeData(
              backgroundColor: const Color(0xFF12141C).withOpacity(0.92),
              surfaceTintColor: Colors.transparent,
              modalBackgroundColor: const Color(0xFF12141C).withOpacity(0.92),
              elevation: 0,
            ),
            listTileTheme: const ListTileThemeData(
              selectedColor: Colors.white,
              iconColor: Colors.white70,
              textColor: Colors.white,
            ),
            filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white.withOpacity(0.16),
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.white.withOpacity(0.04),
                disabledForegroundColor: Colors.white38,
                elevation: 0,
                side: BorderSide(color: Colors.white.withOpacity(0.42)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white.withOpacity(0.14),
                foregroundColor: Colors.white,
                elevation: 0,
                side: BorderSide(color: Colors.white.withOpacity(0.35)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(color: Colors.white.withOpacity(0.35)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
            ),
            tabBarTheme: const TabBarThemeData(
              indicatorColor: Colors.white,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white70,
              dividerColor: Colors.transparent,
            ),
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

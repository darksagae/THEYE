import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:window_manager/window_manager.dart';
import 'package:theye_pos/cloud.dart';
import 'package:theye_ui/theye_ui.dart';

import 'config/produce_config.dart';
import 'db/cloud_tables.dart';
import 'db/produce_database.dart';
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

  // neutralLight's surfacePanel is a faint black wash, meant for glass
  // floating over imagery -- over this till's plain light page it read as
  // grey rather than a card. Solid white, the same fix car_sales_system's
  // charcoal palette already made for the same reason. (Dark mode already
  // looked right, since it's the same neutralDark this defaults to.)
  GlassLiquidTheme.configure(
    dark: GlassPalettes.neutralDark,
    light: GlassPalettes.neutralLight.copyWith(
      surfacePanel: Colors.white,
      surfaceSubtle: Colors.white,
      surfaceDialog: Colors.white,
      glassOverlay: Colors.white,
      // Left a step off white, not whitened alongside the four above: this
      // is what an input field or a selected nav row sits on *inside* an
      // already-white card, and left at neutralLight's default (a 7% black
      // wash) it read as a dark pill against the now-solid-white card.
      surfaceChip: const Color(0xFFF3F4F6),
    ),
  );

  // The online replica. The allowlist lives in db/cloud_tables.dart,
  // next to the schema it describes and where a test can read it.
  CloudSync.configure(
    database: () => ProduceDatabase.instance.db,
    tables: cloudTables,
    portalUrl: () => ProduceConfig.instance.profile.portalUrl,
    token: () => ProduceConfig.instance.profile.cloudToken,
    machineId: () => ProduceConfig.instance.profile.machineId,
    enabled: () => ProduceConfig.instance.profile.usesCloud,
    siteId: () => ProduceConfig.instance.profile.branchId,
    siteName: () => ProduceConfig.instance.profile.branchName,
  );

  final setupDone = await ProduceConfig.instance.load();

  // A push on a timer as well as after a sale, so a day of expenses and
  // shifts with no sale in it still reaches the cloud.
  CloudSync.instance.startPeriodic();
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
          home: setupComplete ? const LoginScreen() : const SetupWizardScreen(),
        ),
      ),
    );
  }
}

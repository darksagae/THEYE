import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:window_manager/window_manager.dart';
import 'package:theye_pos/cloud.dart';
// `show`, because the barrel also exports a TheyeStorage, a PosConfig and
// a Session, and this till has its own of all three.
import 'package:theye_pos/theye_pos.dart' show PhotoStore;
import 'package:theye_ui/theye_ui.dart';

import 'config/pos_config.dart';
import 'db/cloud_tables.dart';
import 'db/pos_database.dart';
import 'config/theye_storage.dart';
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
  // Bring forward any data left in the old hidden app-support folder before
  // anything reads from C:\Users\Public\Theye (or ~/Theye).
  await TheyeStorage.adoptLegacyData('pharma_pos.db');
  // Product pictures. The shared store keeps them wherever it is told to,
  // and this till never configures the shared TheyeStorage -- without this
  // it would throw the first time somebody attached a picture.
  PhotoStore.configureDirectory(TheyeStorage.photos);
  // This product draws its primary action and its focus rings in plain glass
  // rather than the accent, and has done since it shipped: "neutral, matching
  // the home cards (no blue)". That used to live in its own copy of the widget
  // library; now it is a palette the shared widgets read, so the look survives
  // without the copy.
  GlassLiquidTheme.configure(
    dark: GlassPalettes.neutralDark.withNeutralPrimaryAction(),
    // neutralLight's surfacePanel is a faint black wash, meant for glass
    // floating over imagery -- over this till's plain light page it read as
    // grey rather than a card. Solid white, the same fix car_sales_system's
    // charcoal palette already made for the same reason.
    light: GlassPalettes.neutralLight.withNeutralPrimaryAction().copyWith(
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
    database: () => PosDatabase.instance.db,
    tables: cloudTables,
    portalUrl: () => PosConfig.instance.profile.portalUrl,
    token: () => PosConfig.instance.profile.cloudToken,
    machineId: () => PosConfig.instance.profile.machineId,
    enabled: () => PosConfig.instance.profile.usesCloud,
    siteId: () => PosConfig.instance.profile.branchId,
    siteName: () => PosConfig.instance.profile.branchName,
  );

  final setupDone = await PosConfig.instance.load();

  // A push on a timer as well as after a sale, so a day of expenses and
  // shifts with no sale in it still reaches the cloud.
  CloudSync.instance.startPeriodic();
  runApp(AgriPosApp(setupComplete: setupDone));
}

class AgriPosApp extends StatelessWidget {
  final bool setupComplete;
  const AgriPosApp({super.key, required this.setupComplete});

  /// The shared theme, plus this product's own Poppins text theme.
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
          title: PosConfig.instance.profile.companyName.isEmpty
              ? 'THEYE Pharma POS'
              : PosConfig.instance.profile.companyName,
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

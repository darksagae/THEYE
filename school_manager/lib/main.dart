import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'db/cloud_tables.dart';
import 'db/school_manager_database.dart';
import 'screens/home.dart';
import 'screens/level_step.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Names this product's own folder under ~/Theye. Two THEYE products on one
  // machine must not share a database.
  TheyeStorage.configure('SchoolManager');

  // The books need to know which database they are writing to, and what rate
  // to split out of a taxed amount.
  Ledger.configure(
    database: () => SchoolDatabase.instance.db,
    vatRate: () => PosConfig.instance.profile.vatRate,
  );

  // The online replica. The allowlist lives in db/cloud_tables.dart,
  // next to the schema it describes and where a test can read it.
  CloudSync.configure(
    database: () => SchoolDatabase.instance.db,
    tables: cloudTables,
    portalUrl: () => PosConfig.instance.profile.portalUrl,
    token: () => PosConfig.instance.profile.cloudToken,
    machineId: () => PosConfig.instance.profile.machineId,
    enabled: () => PosConfig.instance.profile.usesCloud,
    siteId: () => PosConfig.instance.profile.siteId,
    siteName: () => PosConfig.instance.profile.branchName,
  );

  await windowManager.ensureInitialized();
  await windowManager.waitUntilReadyToShow(
    const WindowOptions(size: Size(1280, 820), minimumSize: Size(1024, 680)),
    () async {
      await windowManager.show();
      await windowManager.focus();
    },
  );

  final profile = await PosConfig.instance.load();

  // A push on a timer as well as after a sale. Four of these products
  // take no money at all, so a sale is not a heartbeat.
  CloudSync.instance.startPeriodic();
  runApp(SchoolApp(setupComplete: profile.setupComplete));
}

class SchoolApp extends StatelessWidget {
  const SchoolApp({super.key, required this.setupComplete});

  final bool setupComplete;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider()..loadFromPrefs(),
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) => MaterialApp(
          title: PosConfig.instance.profile.companyName.isEmpty
              ? 'THEYE School Management'
              : PosConfig.instance.profile.companyName,
          debugShowCheckedModeBanner: false,
          theme: GlassLiquidTheme.materialTheme(Brightness.light),
          darkTheme: GlassLiquidTheme.materialTheme(Brightness.dark),
          // Resolved here rather than handed ThemeMode.system, which Flutter
          // would resolve for itself: two answers to one question shows up as
          // Material widgets in one brightness and glass panels in the other.
          themeMode: theme.isDark ? ThemeMode.dark : ThemeMode.light,
          home: setupComplete
              ? PosLoginScreen(
                  database: () => SchoolDatabase.instance.db,
                  productSalt: 'school_manager',
                  subtitle: 'School Management',
                  fallbackIcon: Icons.school_rounded,
                  onSignedIn: (_) => const SchoolHome(),
                )
              : PosSetupWizard(
                  productTitle: 'School Management',
                  extraSteps: [LevelStep.asStep()],
                  onFinished: (_) => PosLoginScreen(
                    database: () => SchoolDatabase.instance.db,
                    productSalt: 'school_manager',
                    subtitle: 'School Management',
                    fallbackIcon: Icons.school_rounded,
                    onSignedIn: (_) => const SchoolHome(),
                  ),
                ),
        ),
      ),
    );
  }
}

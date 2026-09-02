import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'db/cloud_tables.dart';
import 'db/social_manager_database.dart';
import 'screens/home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Names this product's own folder under ~/Theye. Two THEYE products on one
  // machine must not share a database.
  TheyeStorage.configure('SocialManager');

  // This product takes no money, so the books stay empty — but the shared
  // Settings, Staff and Audit screens expect the ledger to be wired, and an
  // unconfigured Ledger throws the moment one of them is opened.
  Ledger.configure(
    database: () => SocialDatabase.instance.db,
    vatRate: () => PosConfig.instance.profile.vatRate,
  );

  // The online replica. The allowlist lives in db/cloud_tables.dart,
  // next to the schema it describes and where a test can read it.
  CloudSync.configure(
    database: () => SocialDatabase.instance.db,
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
  runApp(SocialApp(setupComplete: profile.setupComplete));
}

class SocialApp extends StatelessWidget {
  const SocialApp({super.key, required this.setupComplete});

  final bool setupComplete;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider()..loadFromPrefs(),
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) => MaterialApp(
          title: PosConfig.instance.profile.companyName.isEmpty
              ? 'THEYE Social Manager'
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
                  database: () => SocialDatabase.instance.db,
                  productSalt: SocialDatabase.productSalt,
                  subtitle: 'Social Manager',
                  fallbackIcon: Icons.groups_rounded,
                  onSignedIn: (_) => const SocialHome(),
                )
              : PosSetupWizard(
                  productTitle: 'Social Manager',
                  onFinished: (_) => PosLoginScreen(
                    database: () => SocialDatabase.instance.db,
                    productSalt: SocialDatabase.productSalt,
                    subtitle: 'Social Manager',
                    fallbackIcon: Icons.groups_rounded,
                    onSignedIn: (_) => const SocialHome(),
                  ),
                ),
        ),
      ),
    );
  }
}

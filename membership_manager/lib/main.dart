import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'db/cloud_tables.dart';
import 'db/membership_manager_database.dart';
import 'screens/home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Names this product's own folder under ~/Theye. Two THEYE products on one
  // machine must not share a database.
  TheyeStorage.configure('MembershipManager');

  // The books need to know which database they are writing to, and what rate
  // to split out of a taxed amount.
  Ledger.configure(
    database: () => MembershipDatabase.instance.db,
    vatRate: () => PosConfig.instance.profile.vatRate,
  );

  // The online replica. The allowlist lives in db/cloud_tables.dart,
  // next to the schema it describes and where a test can read it.
  CloudSync.configure(
    database: () => MembershipDatabase.instance.db,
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
  runApp(MembershipApp(setupComplete: profile.setupComplete));
}

class MembershipApp extends StatelessWidget {
  const MembershipApp({super.key, required this.setupComplete});

  final bool setupComplete;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider()..loadFromPrefs(),
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) => MaterialApp(
          title: PosConfig.instance.profile.companyName.isEmpty
              ? 'THEYE Membership Management'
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
                  database: () => MembershipDatabase.instance.db,
                  productSalt: 'membership_manager',
                  subtitle: 'Membership Management',
                  fallbackIcon: Icons.badge_rounded,
                  onSignedIn: (_) => const MembershipHome(),
                )
              : PosSetupWizard(
                  productTitle: 'Membership Management',
                  onFinished: (_) => PosLoginScreen(
                    database: () => MembershipDatabase.instance.db,
                    productSalt: 'membership_manager',
                    subtitle: 'Membership Management',
                    fallbackIcon: Icons.badge_rounded,
                    onSignedIn: (_) => const MembershipHome(),
                  ),
                ),
        ),
      ),
    );
  }
}

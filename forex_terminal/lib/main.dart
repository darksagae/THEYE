import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'brokers/deriv_broker.dart';
import 'brokers/broker.dart';
import 'db/cloud_tables.dart';
import 'db/forex_terminal_database.dart';
import 'screens/home.dart';
import 'trading/desk.dart';
import 'trading/vault.dart';

Future<void> main() => startForex();

Future<void> startForex({
  Broker? broker,
  String productFolder = 'ForexTerminal',
  String? buildLabel,
}) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Names this product's own folder under ~/Theye. Two THEYE products on one
  // machine must not share a database.
  TheyeStorage.configure(productFolder);

  // The books need to know which database they are writing to, and what rate
  // to split out of a taxed amount.
  Ledger.configure(
    database: () => ForexDatabase.instance.db,
    vatRate: () => PosConfig.instance.profile.vatRate,
  );

  // The online replica. The allowlist lives in db/cloud_tables.dart,
  // next to the schema it describes and where a test can read it.
  CloudSync.configure(
    database: () => ForexDatabase.instance.db,
    tables: cloudTables,
    portalUrl: () => PosConfig.instance.profile.portalUrl,
    token: () => PosConfig.instance.profile.cloudToken,
    machineId: () => PosConfig.instance.profile.machineId,
    enabled: () => PosConfig.instance.profile.usesCloud,
    siteId: () => PosConfig.instance.profile.siteId,
    siteName: () => PosConfig.instance.profile.branchName,
  );

  // The desk, on Deriv. Every screen goes through this rather than touching a
  // broker, so the risk limits cannot be walked around by a screen that
  // forgot to ask.
  TradingDesk.use(TradingDesk(broker: broker ?? DerivBroker()));

  await windowManager.ensureInitialized();
  await windowManager.waitUntilReadyToShow(
    // The same window every other shell product asks for. A terminal wants
    // width, but 1440 is wider than the 1400px display the screenshot sweep
    // runs on, so the window could not fit and was placed off its own
    // origin -- which put the login card somewhere the sweep does not click.
    const WindowOptions(size: Size(1280, 820), minimumSize: Size(1024, 680)),
    () async {
      await windowManager.show();
      await windowManager.focus();
    },
  );

  final profile = await PosConfig.instance.load();

  // Reattach the account saved last time, if there is one. Deliberately not
  // awaited: the terminal opens on cached candles and a watchlist whether or
  // not the broker answers, and a slow socket must not hold up the window.
  unawaited(_reconnect());

  CloudSync.instance.startPeriodic();
  runApp(
    ForexApp(setupComplete: profile.setupComplete, buildLabel: buildLabel),
  );
}

/// Fire-and-forget, on purpose. Nothing here is allowed to stop the app
/// opening: a desk with no broker still charts from its cache.
void unawaited(Future<void> future) {
  future.catchError((Object _) {});
}

Future<void> _reconnect() async {
  final saved = await BrokerVault().read();
  if (saved == null) return;
  try {
    await TradingDesk.instance.connect(saved);
  } catch (_) {
    // A stale or revoked token is a thing to be told about on the Account
    // screen, not a reason to refuse to start.
  }
}

class ForexApp extends StatelessWidget {
  const ForexApp({super.key, required this.setupComplete, this.buildLabel});

  final bool setupComplete;
  final String? buildLabel;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider()..loadFromPrefs(),
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) => MaterialApp(
          title: PosConfig.instance.profile.companyName.isEmpty
              ? 'THEYE Forex Terminal'
              : PosConfig.instance.profile.companyName,
          debugShowCheckedModeBanner: false,
          builder: buildLabel == null
              ? null
              : (context, child) => Banner(
                  message: buildLabel!,
                  location: BannerLocation.topEnd,
                  color: Colors.green.shade800,
                  child: child!,
                ),
          theme: GlassLiquidTheme.materialTheme(Brightness.light),
          darkTheme: GlassLiquidTheme.materialTheme(Brightness.dark),
          // Resolved here rather than handed ThemeMode.system, which Flutter
          // would resolve for itself: two answers to one question shows up as
          // Material widgets in one brightness and glass panels in the other.
          themeMode: theme.isDark ? ThemeMode.dark : ThemeMode.light,
          home: setupComplete
              ? PosLoginScreen(
                  database: () => ForexDatabase.instance.db,
                  productSalt: ForexDatabase.productSalt,
                  subtitle: 'Forex Terminal',
                  fallbackIcon: Icons.candlestick_chart_rounded,
                  onSignedIn: (_) => const ForexHome(),
                )
              : PosSetupWizard(
                  productTitle: 'Forex Terminal',
                  onFinished: (_) => PosLoginScreen(
                    database: () => ForexDatabase.instance.db,
                    productSalt: ForexDatabase.productSalt,
                    subtitle: 'Forex Terminal',
                    fallbackIcon: Icons.candlestick_chart_rounded,
                    onSignedIn: (_) => const ForexHome(),
                  ),
                ),
        ),
      ),
    );
  }
}

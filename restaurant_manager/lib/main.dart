import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'db/restaurant_manager_database.dart';
import 'screens/home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Names this product's own folder under ~/Theye. Two THEYE products on one
  // machine must not share a database.
  TheyeStorage.configure('RestaurantManager');

  // The books need to know which database they are writing to, and what rate
  // to split out of a taxed amount.
  Ledger.configure(
    database: () => RestaurantDatabase.instance.db,
    vatRate: () => PosConfig.instance.profile.vatRate,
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
  runApp(RestaurantApp(setupComplete: profile.setupComplete));
}

class RestaurantApp extends StatelessWidget {
  const RestaurantApp({super.key, required this.setupComplete});

  final bool setupComplete;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider()..loadFromPrefs(),
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) => MaterialApp(
          title: PosConfig.instance.profile.companyName.isEmpty
              ? 'THEYE Restaurant Management'
              : PosConfig.instance.profile.companyName,
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            scaffoldBackgroundColor: GlassLiquidTheme.currentBackground,
            colorScheme: ColorScheme.fromSeed(
              seedColor: GlassLiquidTheme.accentBlue,
              brightness: Brightness.dark,
            ),
          ),
          home: setupComplete
              ? PosLoginScreen(
                  database: () => RestaurantDatabase.instance.db,
                  productSalt: 'restaurant_manager',
                  subtitle: 'Restaurant Management',
                  fallbackIcon: Icons.restaurant_rounded,
                  onSignedIn: (_) => const RestaurantHome(),
                )
              : PosSetupWizard(
                  productTitle: 'Restaurant Management',
                  onFinished: (_) => PosLoginScreen(
                    database: () => RestaurantDatabase.instance.db,
                    productSalt: 'restaurant_manager',
                    subtitle: 'Restaurant Management',
                    fallbackIcon: Icons.restaurant_rounded,
                    onSignedIn: (_) => const RestaurantHome(),
                  ),
                ),
        ),
      ),
    );
  }
}

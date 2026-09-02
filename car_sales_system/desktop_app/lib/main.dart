import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:bitsdojo_window/bitsdojo_window.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_ui/theme.dart';

import 'theme/charcoal_palette.dart';
import 'screens/root_gate.dart';
import 'providers/sales_provider.dart';
import 'providers/customer_provider.dart';
import 'providers/invoice_provider.dart';
import 'providers/payment_provider.dart';
import 'providers/vehicle_provider.dart';
import 'providers/demand_letter_provider.dart';
import 'providers/payment_reminder_provider.dart';
import 'services/remote_command_executor.dart';
import 'services/pairing_service.dart';
import 'services/heartbeat_service.dart';
import 'services/whatsapp_service_manager.dart';
import 'services/session_timeout_service.dart';
import 'services/machine_relay_service.dart';
import 'widgets/machine_lock_overlay.dart';
import 'services/company/company_config.dart';
import 'package:theye_pos/cloud.dart';

import 'db/cloud_uplink.dart';
import 'services/company/window_branding.dart';
import 'screens/setup/setup_wizard_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // This product's charcoal, handed to the shared theme as configuration.
  // Before runApp, and before any screen reads a colour off the theme.
  GlassLiquidTheme.configure(
    dark: CharcoalPalettes.dark,
    light: CharcoalPalettes.light,
  );

  // Load the per-company profile first — branding and feature gates
  // everywhere else depend on it.
  final setupDone = await CompanyConfig.instance.load();
  final profile = CompanyConfig.instance.profile;

  // Initialize database factory for Linux/Desktop
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  // Cloud/remote services only make sense once setup is done and the
  // company chose an online mode.
  if (setupDone && profile.hasOwnCloud) {
    // The estate's sync: the same push every other product makes, over the
    // same /api/sync/* routes, with the same per-machine token. Car sales had
    // its own cloud layer for pairing and remote commands and never joined
    // this one, which is why it was the one product with no cloud copy and so
    // no web.
    await CloudUplink.attach();
    CloudSync.instance.startPeriodic();

    await MachineRelayService().initialize();

    // Initialize remote command system only if device is paired
    try {
      final paired = await PairingService().isPaired();
      if (paired) {
        await RemoteCommandExecutor().initialize();
        await HeartbeatService().start(interval: const Duration(seconds: 20));
      } else {
        print('Remote commands disabled until pairing is approved.');
      }
    } catch (e) {
      print('Warning: Could not initialize remote command system: $e');
      // Continue app startup even if remote commands fail
    }
  }

  // Initialize WhatsApp service manager (auto-start service)
  if (setupDone) {
    try {
      await WhatsAppServiceManager().initialize();
      print('✅ WhatsApp service manager initialized');
    } catch (e) {
      print('Warning: Could not initialize WhatsApp service manager: $e');
      // Continue app startup even if WhatsApp service fails
      // App will fallback to manual WhatsApp method
    }
  }

  // Initialize window settings for all desktop platforms
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    doWhenWindowReady(() {
      const initialSize = Size(1280, 800);
      appWindow.minSize = const Size(1024, 640);
      appWindow.size = initialSize;
      appWindow.alignment = Alignment.center;
      applyDesktopWindowTitle();
      appWindow.show();
    });
  }

  runApp(SalesSystemApp(setupComplete: setupDone));
}

class SalesSystemApp extends StatefulWidget {
  final bool setupComplete;
  const SalesSystemApp({super.key, this.setupComplete = false});

  @override
  State<SalesSystemApp> createState() => _SalesSystemAppState();
}

class _SalesSystemAppState extends State<SalesSystemApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Cleanup WhatsApp service when app closes
    WhatsAppServiceManager().cleanup();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      SessionTimeoutService.instance.checkIdleOnResume();
    }
    if (state == AppLifecycleState.detached ||
        state == AppLifecycleState.paused) {
      // App is closing or being suspended
      WhatsAppServiceManager().cleanup();
    }
  }

  /// This product's own Material theme, now asked which brightness it is for.
  ///
  /// It keeps its own rather than using GlassLiquidTheme.materialTheme because
  /// it carries button, input and colour-scheme overrides the shared one
  /// deliberately does not. The GlassLiquidTheme getters inside it already
  /// resolve against whichever palette is current, so the charcoal identity
  /// survives untouched.
  ThemeData _material(Brightness brightness) {
    return ThemeData(
      primarySwatch: Colors.grey,
      primaryColor: GlassLiquidTheme.glassAccent,
      scaffoldBackgroundColor: GlassLiquidTheme.currentBackground,
      textTheme: GoogleFonts.poppinsTextTheme(
        (brightness == Brightness.dark ? ThemeData.dark() : ThemeData.light())
            .textTheme,
      ),
      visualDensity: VisualDensity.adaptivePlatformDensity,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF3A3A3A),
        brightness: brightness,
        primary: GlassLiquidTheme.glassAccent,
        secondary: GlassLiquidTheme.accentGreen,
        surface: GlassLiquidTheme.glassPrimary,
        background: GlassLiquidTheme.currentBackground,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: GlassLiquidTheme.glassAccent,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          ),
          elevation: 0,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: GlassLiquidTheme.glassPrimary,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          borderSide: BorderSide(color: GlassLiquidTheme.glassBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          borderSide: BorderSide(color: GlassLiquidTheme.glassBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          borderSide: BorderSide(color: GlassLiquidTheme.glassBorder, width: 2),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ThemeProvider()..loadFromPrefs()),
        ChangeNotifierProvider(create: (_) => SalesProvider()),
        ChangeNotifierProvider(create: (_) => CustomerProvider()),
        ChangeNotifierProvider(create: (_) => InvoiceProvider()),
        ChangeNotifierProvider(create: (_) => PaymentProvider()),
        ChangeNotifierProvider(create: (_) => VehicleProvider()),
        ChangeNotifierProvider(create: (_) => DemandLetterProvider()),
        ChangeNotifierProvider(create: (_) => PaymentReminderProvider()),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) => MaterialApp(
          navigatorKey: SessionTimeoutService.navigatorKey,
          title: desktopWindowTitle(),
          debugShowCheckedModeBanner: false,
          theme: _material(Brightness.light),
          darkTheme: _material(Brightness.dark),
          // Resolved here rather than handed ThemeMode.system, which Flutter
          // would resolve for itself: two answers to one question shows up as
          // Material widgets in one brightness and glass panels in the other.
          themeMode: theme.isDark ? ThemeMode.dark : ThemeMode.light,
          builder: (context, child) {
            // Pointer + keyboard bump the idle timer. The window's title bar is
            // the operating system's own -- no custom one, so there is exactly
            // one set of minimise/maximise/close controls.
            return MachineLockOverlay(
              child: SessionActivityWrapper(
                child: child ?? const SizedBox.shrink(),
              ),
            );
          },
          home: widget.setupComplete
              ? const RootGate()
              : const SetupWizardScreen(),
        ),
      ),
    );
  }
}

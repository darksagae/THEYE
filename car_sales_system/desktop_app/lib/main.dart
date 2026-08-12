import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import 'widgets/desktop_frame.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'screens/root_gate.dart';
import 'providers/sales_provider.dart';
import 'providers/customer_provider.dart';
import 'providers/invoice_provider.dart';
import 'providers/payment_provider.dart';
import 'providers/vehicle_provider.dart';
import 'providers/demand_letter_provider.dart';
import 'providers/payment_reminder_provider.dart';
import 'providers/theme_provider.dart';
import 'widgets/glass_liquid_theme.dart';
import 'services/remote_command_executor.dart';
import 'services/pairing_service.dart';
import 'services/heartbeat_service.dart';
import 'services/whatsapp_service_manager.dart';
import 'services/session_timeout_service.dart';
import 'services/machine_relay_service.dart';
import 'widgets/machine_lock_overlay.dart';
import 'services/company/company_config.dart';
import 'services/company/branding_push_service.dart';
import 'screens/setup/setup_wizard_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Load the per-company profile first — branding and feature gates
  // everywhere else depend on it.
  final setupDone = await CompanyConfig.instance.load();

  // Warm the logo cache so the title bar and login screen paint the company's
  // logo on the first frame instead of flashing the initials placeholder.
  await CompanyConfig.instance.logoBytes();

  // Initialize database factory for Linux/Desktop
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  // Cloud/remote services only make sense once setup is done and the company
  // chose an online mode. An "Offline only" install starts none of them: no
  // relay, no pairing, no heartbeat, no WhatsApp queue, no branding push.
  final cloudEnabled = CompanyConfig.instance.cloudEnabled;
  if (cloudEnabled) {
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

  // The WhatsApp queue runs through the client's Postgres and the control
  // app's phone server, so it belongs to the cloud side of the split too.
  if (cloudEnabled) {
    try {
      await WhatsAppServiceManager().initialize();
      print('✅ WhatsApp service manager initialized');
    } catch (e) {
      print('Warning: Could not initialize WhatsApp service manager: $e');
      // Continue app startup even if WhatsApp service fails
      // App will fallback to manual WhatsApp method
    }

    // Catch the control app up on any branding it missed while it was off the
    // network. No-ops when nothing changed; never blocks startup.
    unawaited(BrandingPushService.instance.pushIfChanged());
  } else if (setupDone) {
    print('ℹ️ Offline-only install — cloud, control centre and WhatsApp queue '
        'are disabled by the company profile.');
  }

  // Hide the native title bar and draw our own, matching the other THEYE
  // products. Without `titleBarStyle: hidden` the GTK header bar from the
  // Linux runner stacks on top of [DesktopFrame]'s bar — two title bars.
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    await windowManager.ensureInitialized();
    unawaited(windowManager.waitUntilReadyToShow(
      const WindowOptions(
        size: Size(1280, 800),
        minimumSize: Size(1024, 640),
        center: true,
        backgroundColor: Colors.transparent,
        skipTaskbar: false,
        titleBarStyle: TitleBarStyle.hidden,
      ),
      () async {
        await windowManager.show();
        await windowManager.focus();
      },
    ));
  }

  runApp(SalesSystemApp(setupComplete: setupDone));
}

class SalesSystemApp extends StatefulWidget {
  final bool setupComplete;
  const SalesSystemApp({super.key, this.setupComplete = false});

  @override
  State<SalesSystemApp> createState() => _SalesSystemAppState();
}

class _SalesSystemAppState extends State<SalesSystemApp> with WidgetsBindingObserver {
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
    if (state == AppLifecycleState.detached || state == AppLifecycleState.paused) {
      // App is closing or being suspended
      WhatsAppServiceManager().cleanup();
    }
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
      child: MaterialApp(
        navigatorKey: SessionTimeoutService.navigatorKey,
        title: CompanyConfig.instance.profile.companyName.isEmpty
            ? 'THEYE Car Sales System'
            : CompanyConfig.instance.profile.companyName,
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          scaffoldBackgroundColor: GlassLiquidTheme.currentBackground,
          textTheme: GoogleFonts.poppinsTextTheme(
            ThemeData.dark().textTheme,
          ),
          visualDensity: VisualDensity.adaptivePlatformDensity,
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
              borderSide: BorderSide(
                color: Colors.white.withOpacity(0.55),
                width: 2,
              ),
            ),
          ),
          useMaterial3: true,
        ),
        builder: (context, child) {
          // Pointer + keyboard bump idle timer; DesktopFrame for custom title bar on Windows
          return DesktopFrame(
            title: CompanyConfig.instance.profile.companyName.isEmpty
                ? 'THEYE Car Sales System'
                : CompanyConfig.instance.profile.companyName,
            child: MachineLockOverlay(
              child: SessionActivityWrapper(
                child: child ?? const SizedBox.shrink(),
              ),
            ),
          );
        },
        home: widget.setupComplete
            ? const RootGate()
            : const SetupWizardScreen(),
      ),
    );
  }
}
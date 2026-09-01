import 'dart:io';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:provider/provider.dart';
import 'package:theye_ui/theye_ui.dart';
import 'package:window_manager/window_manager.dart';

import 'config/movie_box_config.dart';
import 'db/movie_box_database.dart';
import 'screens/app_shell.dart';
import 'screens/setup_wizard_screen.dart';

/// Desktop-only. Android and iOS have no window to manage, and calling into
/// window_manager there throws at startup.
bool get _isDesktop =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Must run before any Player is constructed.
  MediaKit.ensureInitialized();

  // Picks sqflite vs sqflite_common_ffi for this platform. See
  // MovieBoxDatabase for why this cannot be unconditional the way it is in the
  // POS products.
  MovieBoxDatabase.initialiseFactory();

  if (_isDesktop) {
    await windowManager.ensureInitialized();
    await windowManager.waitUntilReadyToShow(
      const WindowOptions(
        size: Size(1280, 800),
        minimumSize: Size(880, 600),
        titleBarStyle: TitleBarStyle.normal,
      ),
      () async {
        await windowManager.show();
        await windowManager.focus();
      },
    );
  }

  final profile = await MovieBoxConfig.instance.load();

  runApp(MovieBoxApp(setupComplete: profile.setupComplete));
}

class MovieBoxApp extends StatelessWidget {
  const MovieBoxApp({super.key, required this.setupComplete});

  final bool setupComplete;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => ThemeProvider()..loadFromPrefs(),
      child: Consumer<ThemeProvider>(
        builder: (context, theme, _) => MaterialApp(
          title: MovieBoxConfig.instance.profile.operatorName.isEmpty
              ? 'THEYE Movie Box'
              : MovieBoxConfig.instance.profile.operatorName,
          debugShowCheckedModeBanner: false,
          // Dark on purpose, and the only product in the estate that is.
          //
          // The other twelve share PosSettingsScreen, whose Appearance section
          // offers light, dark and system; this one has its own Settings with
          // no such section, because it is a screening room browser driven by
          // a remote — a white screen in a dark room is the wrong answer, so
          // the choice is not offered rather than offered and ignored.
          //
          // ThemeProvider above is still doing work: it supplies the
          // background colours read through GlassLiquidTheme below. Only the
          // brightness is pinned.
          theme: ThemeData(
            useMaterial3: true,
            brightness: Brightness.dark,
            scaffoldBackgroundColor: GlassLiquidTheme.currentBackground,
            colorScheme: ColorScheme.fromSeed(
              seedColor: GlassLiquidTheme.accentBlue,
              brightness: Brightness.dark,
            ),
          ),
          home: setupComplete ? const AppShell() : const SetupWizardScreen(),
        ),
      ),
    );
  }
}

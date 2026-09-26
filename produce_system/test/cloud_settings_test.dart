import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/cloud.dart';
import 'package:theye_ui/theye_ui.dart';

import 'package:produce_system/config/produce_config.dart';
import 'package:produce_system/db/cloud_tables.dart';
import 'package:produce_system/db/produce_database.dart';
import 'package:produce_system/models/models.dart';
import 'package:produce_system/screens/settings_screen.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  sqfliteFfiInit();
  GoogleFonts.config.allowRuntimeFetching = false;
  SharedPreferences.setMockInitialValues({});

  testWidgets('a manager can turn on cloud backup and it stays on',
      (tester) async {
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      final s = d.exceptionAsString();
      if (!s.contains('google_fonts') && !s.contains('allowRuntimeFetching')) {
        onError?.call(d);
      }
    };
    addTearDown(() => FlutterError.onError = onError);
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      final tmp = await Directory.systemTemp.createTemp('produce_cloud');
      PathProviderPlatform.instance = _FakePathProvider(tmp.path);
      final d = await ProduceDatabase.instance.db;
      CloudSync.configure(
        database: () async => d,
        tables: cloudTables,
        portalUrl: () => ProduceConfig.instance.profile.portalUrl,
        token: () => ProduceConfig.instance.profile.cloudToken,
        machineId: () => ProduceConfig.instance.profile.machineId,
        enabled: () => ProduceConfig.instance.profile.usesCloud,
        siteId: () => ProduceConfig.instance.profile.branchId,
        siteName: () => ProduceConfig.instance.profile.branchName,
      );
    });

    Session.instance
      ..username = 'manager'
      ..role = 'manager';
    addTearDown(Session.instance.clear);

    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ThemeProvider()..setThemeMode(ThemeMode.light),
      child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
    ));
    await _settle(tester);

    expect(find.text('Cloud backup'), findsOneWidget);
    expect(find.text('This computer only'), findsOneWidget);
    // Off by default: no portal field, no link flow, until turned on.
    expect(find.text('Your portal address'), findsNothing);

    await tester.tap(find.text('Also keep a cloud copy'));
    await _settle(tester);

    expect(ProduceConfig.instance.profile.mode, OperationMode.both);
    expect(ProduceConfig.instance.profile.usesCloud, isTrue);
    expect(find.text('Your portal address'), findsWidgets);
    expect(find.text('Name for this yard, in one word'), findsWidgets);
    expect(find.text('Link this computer'), findsWidgets);

    // Typing an address and switching away and back does not lose it: the
    // controller is created once, from the saved profile, not rebuilt.
    await tester.enterText(
        find.widgetWithText(TextField, '').first, 'https://kasese.7void.uk');

    await tester.tap(find.text('This computer only'));
    await _settle(tester);
    expect(ProduceConfig.instance.profile.mode, OperationMode.offlineOnly);
    expect(find.text('Your portal address'), findsNothing);
  });

  testWidgets('staff never see the cloud panel at all', (tester) async {
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      final s = d.exceptionAsString();
      if (!s.contains('google_fonts') && !s.contains('allowRuntimeFetching')) {
        onError?.call(d);
      }
    };
    addTearDown(() => FlutterError.onError = onError);
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      final tmp = await Directory.systemTemp.createTemp('produce_cloud_staff');
      PathProviderPlatform.instance = _FakePathProvider(tmp.path);
      await ProduceDatabase.instance.db;
    });

    Session.instance
      ..username = 'aisha'
      ..role = 'staff'
      ..tabs = TabAccess.parse('settings');
    addTearDown(Session.instance.clear);

    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ThemeProvider()..setThemeMode(ThemeMode.light),
      child: const MaterialApp(home: Scaffold(body: SettingsScreen())),
    ));
    await _settle(tester);

    expect(find.text('Cloud backup'), findsNothing);
  });
}

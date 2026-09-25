import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_ui/theye_ui.dart';

import 'package:produce_system/db/ledgers.dart';
import 'package:produce_system/models/models.dart';
import 'package:produce_system/db/produce_database.dart';
import 'package:produce_system/screens/poe_tab.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

void main() {
  sqfliteFfiInit();
  GoogleFonts.config.allowRuntimeFetching = false;
  SharedPreferences.setMockInitialValues({});

  testWidgets(
      'a trader\'s goods settle their loan on save, and the next client '
      'gets a clean sheet', (tester) async {
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      final s = d.exceptionAsString();
      if (!s.contains('google_fonts') && !s.contains('allowRuntimeFetching')) {
        onError?.call(d);
      }
    };
    addTearDown(() => FlutterError.onError = onError);
    tester.view.physicalSize = const Size(1600, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    // Loans are the manager's: a staff session would be offered none.
    Session.instance
      ..username = 'manager'
      ..role = 'manager';
    addTearDown(Session.instance.clear);

    late Database d;
    late int sheet;
    await tester.runAsync(() async {
      final tmp = await Directory.systemTemp.createTemp('produce_poe_save');
      PathProviderPlatform.instance = _FakePathProvider(tmp.path);
      d = await ProduceDatabase.instance.db;
      await Ledgers.giveLoan(d,
          person: 'JUDE', amount: 2000000, operator: 'manager');
      sheet = await Ledgers.activeSheet(d, operator: 'manager', laborPerBag: 1500);
      await d.update('poe_sheets', {'name': 'JUDE YELLOW', 'price_per_kg': 2900},
          where: 'id = ?', whereArgs: [sheet]);
      const kg = [145, 115, 156, 154, 123, 134, 133, 129, 178, 134, 142, 156,
          154, 137, 167];
      for (var i = 0; i < kg.length; i++) {
        await d.insert('poe_bags', {'sheet_id': sheet, 'position': i, 'kg': kg[i]});
      }
    });

    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 300));
      }
    }

    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ThemeProvider()..setThemeMode(ThemeMode.light),
      child: const MaterialApp(home: Scaffold(body: PoeTab())),
    ));
    await settle();

    // The name found Jude's loan by itself.
    expect(find.text('Loan · JUDE'), findsOneWidget);
    expect(find.text('4,232,800'), findsOneWidget); // 6,232,800 − 2,000,000

    await tester.tap(find.text('Save — next client'));
    await settle();
    expect(find.text('Settles UGX 2,000,000 of JUDE\'s loan'), findsOneWidget);
    await tester.tap(find.text('Offloading'));
    await settle();

    final saved = await tester.runAsync(() async =>
        (await d.query('poe_sheets', where: 'id = ?', whereArgs: [sheet])).single);
    expect(saved!['filed_as'], 'offloading');
    expect(saved['loan_settled'], 2000000);
    final owed = await tester.runAsync(() => Ledgers.loanBalances(d));
    expect(owed!['JUDE']?.theyOwe, 0);

    // A new, empty sheet for whoever is next.
    expect(find.text('NAME — e.g. JUDE YELLOW'), findsOneWidget);
    expect(find.text('Loan · JUDE'), findsNothing);
  });
}

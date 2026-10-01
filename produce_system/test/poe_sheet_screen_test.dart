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

import 'package:produce_system/db/produce_database.dart';
import 'package:produce_system/screens/poe_sheet_screen.dart';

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

  testWidgets('typing a weight and Enter fills the cell and moves down',
      (tester) async {
    // Fonts are not bundled in tests; a missing one is not what this checks.
    final onError = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('google_fonts') &&
          !d.exceptionAsString().contains('allowRuntimeFetching')) {
        onError?.call(d);
      }
    };
    addTearDown(() => FlutterError.onError = onError);

    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late int sheet;
    await tester.runAsync(() async {
      final tmp = await Directory.systemTemp.createTemp('produce_poe_ui');
      PathProviderPlatform.instance = _FakePathProvider(tmp.path);
      final d = await ProduceDatabase.instance.db;
      sheet = await d.insert('poe_sheets', {
        'name': 'JUDE YELLOW',
        'price_per_kg': 2900,
        'labor_per_bag': 1500,
        'operator': 'manager',
        'started_at': DateTime.now().toIso8601String(),
      });
      const kg = [145, 115, 156, 154, 123, 134, 133, 129, 178, 134, 142, 156,
          154, 137, 167];
      for (var i = 0; i < kg.length; i++) {
        await d.insert('poe_bags',
            {'sheet_id': sheet, 'position': i, 'kg': kg[i]});
      }
    });

    Future<void> settle() async {
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
    }

    await tester.pumpWidget(ChangeNotifierProvider(
      create: (_) => ThemeProvider()..setThemeMode(ThemeMode.light),
      child: MaterialApp(
          home: Scaffold(body: PoeSheetEditor(sheetId: sheet))),
    ));
    await settle();
    expect(find.text('6,232,800'), findsOneWidget);

    // The name comes first, then the cells column by column, so TextField
    // n + 1 is position n.
    await tester.enterText(find.byType(TextField).at(16), '150');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle();

    // 2307 kg × 2900 − 16 bags × 1500.
    expect(find.text('6,666,300'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'POE cell 16');

    // Clearing a cell keeps its row at 0 rather than deleting it.
    await tester.enterText(find.byType(TextField).at(1), '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle();
    expect(find.text('6,247,300'), findsOneWidget); // 2162 × 2900 − 15 × 1500

    final rows = await tester.runAsync(() async =>
        (await ProduceDatabase.instance.db).query('poe_bags',
            where: 'sheet_id = ? AND position IN (0, 15)',
            whereArgs: [sheet],
            orderBy: 'position'));
    expect(rows!.map((r) => r['kg']), [0, 150]);

    // A weight typed but not yet entered is kept when the sheet is closed.
    await tester.enterText(find.byType(TextField).at(17), '133');
    await tester.pumpWidget(const SizedBox());
    await settle();
    final kept = await tester.runAsync(() async =>
        (await ProduceDatabase.instance.db).query('poe_bags',
            where: 'sheet_id = ? AND position = 16', whereArgs: [sheet]));
    expect(kept!.single['kg'], 133);
  });
}

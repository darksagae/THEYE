import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:produce_system/db/ledgers.dart';
import 'package:produce_system/db/produce_database.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.dir);
  final String dir;
  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

void main() {
  sqfliteFfiInit();
  late Database d;

  setUpAll(() async {
    final tmp = await Directory.systemTemp.createTemp('produce_ledgers');
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);
    d = await ProduceDatabase.instance.db;
  });

  Future<int> judeSheet() async {
    final id = await Ledgers.activeSheet(d, operator: 'manager', laborPerBag: 1500);
    await d.update('poe_sheets', {'name': 'JUDE YELLOW', 'price_per_kg': 2900},
        where: 'id = ?', whereArgs: [id]);
    const kg = [145, 115, 156, 154, 123, 134, 133, 129, 178, 134, 142, 156,
        154, 137, 167];
    for (var i = 0; i < kg.length; i++) {
      await d.insert('poe_bags', {'sheet_id': id, 'position': i, 'kg': kg[i]});
    }
    return id;
  }

  test('saving files the sheet and opens a fresh one for the next client',
      () async {
    final id = await judeSheet();
    expect(await Ledgers.activeSheet(d, operator: 'manager', laborPerBag: 1500),
        id, reason: 'still the same sheet until it is saved');

    await Ledgers.saveSheet(d,
        sheetId: id, filedAs: FiledAs.offloading, operator: 'manager');
    final s = (await d.query('poe_sheets', where: 'id = ?', whereArgs: [id])).single;
    expect(s['status'], 'registered');
    expect(s['filed_as'], 'offloading');

    final next =
        await Ledgers.activeSheet(d, operator: 'manager', laborPerBag: 1500);
    expect(next, isNot(id));
  });

  test('goods from a trader settle their loan, and the history is kept',
      () async {
    await Ledgers.giveLoan(d,
        person: 'jude', amount: 2000000, operator: 'manager', note: 'Bwera');
    expect((await Ledgers.loanBalances(d))['JUDE'], 2000000);

    final id = await judeSheet();
    final settled = await Ledgers.saveSheet(d,
        sheetId: id, filedAs: FiledAs.pending, operator: 'manager',
        trader: 'JUDE');
    expect(settled, 2000000);
    expect((await Ledgers.loanBalances(d))['JUDE'], 0);

    final history = await d.query('loan_entries',
        where: 'person = ?', whereArgs: ['JUDE'], orderBy: 'id');
    expect(history.map((e) => e['kind']), ['given', 'settled']);
    expect(history.last['poe_sheet_id'], id);

    // Pending until someone decides where it went.
    await Ledgers.fileSheet(d, id, FiledAs.onloading);
    final s = (await d.query('poe_sheets', where: 'id = ?', whereArgs: [id])).single;
    expect(s['filed_as'], 'onloading');
    expect(s['loan_settled'], 2000000);
  });

  test('a loan larger than the goods stays partly owed', () async {
    await Ledgers.giveLoan(d, person: 'KATO', amount: 7000000, operator: 'manager');
    final id = await judeSheet();
    final settled = await Ledgers.saveSheet(d,
        sheetId: id, filedAs: FiledAs.offloading, operator: 'manager',
        trader: 'KATO');
    expect(settled, 6232800);
    expect((await Ledgers.loanBalances(d))['KATO'], 767200);

    await Ledgers.repay(d, person: 'Kato', amount: 767200, operator: 'manager');
    expect((await Ledgers.loanBalances(d))['KATO'], 0);
  });
}

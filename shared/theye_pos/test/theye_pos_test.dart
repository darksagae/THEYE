import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  group('PosProfile', () {
    test('rejects a name that is too short to be deliberate', () {
      expect(PosProfile.validateCompanyName('AB'), isNotNull);
    });

    test('rejects a name too long for a receipt header', () {
      expect(
        PosProfile.validateCompanyName('one two three four five six seven '
            'eight nine ten eleven'),
        isNotNull,
      );
    });

    test('accepts an ordinary company name', () {
      expect(PosProfile.validateCompanyName('Kampala Pharmacy'), isNull);
    });

    test('initials come from the first two words', () {
      expect((PosProfile(companyName: 'Kampala Pharmacy')).initials, 'KP');
      expect((PosProfile(companyName: 'Jumia')).initials, 'JU');
      expect((PosProfile(companyName: '')).initials, '');
    });

    test('round-trips through JSON', () {
      final p = PosProfile(
        companyName: 'Kampala Pharmacy',
        currency: 'UGX',
        vatRate: 18,
        setupComplete: true,
      );
      final back = PosProfile.fromJson(p.toJson());
      expect(back.companyName, 'Kampala Pharmacy');
      expect(back.vatRate, 18);
      expect(back.setupComplete, isTrue);
    });
  });

  group('PosCoreSchema.hashPassword', () {
    test('is salted per product', () {
      // Two THEYE systems with the same password must not share a hash, or a
      // leak from one is a leak from all of them.
      final a = PosCoreSchema.hashPassword('school_manager', 'manager');
      final b = PosCoreSchema.hashPassword('property_manager', 'manager');
      expect(a, isNot(b));
    });

    test('is stable for the same input', () {
      expect(
        PosCoreSchema.hashPassword('school_manager', 'hunter2'),
        PosCoreSchema.hashPassword('school_manager', 'hunter2'),
      );
    });

    test('does not store the password itself', () {
      final hash = PosCoreSchema.hashPassword('school_manager', 'hunter2');
      expect(hash, isNot(contains('hunter2')));
      expect(hash, hasLength(64)); // sha256 hex
    });
  });

  group('channelAccount', () {
    test('cash goes to cash', () {
      expect(Ledger.channelAccount('cash'), Ledger.cash);
    });

    test('mobile money has its own account', () {
      expect(Ledger.channelAccount('mobile'), Ledger.mobileMoney);
    });

    test('bank and card both settle through the bank account', () {
      // Booking a transfer to Cash on Hand would make the drawer
      // reconciliation expect notes nobody ever handed over.
      expect(Ledger.channelAccount('bank'), Ledger.cardBank);
      expect(Ledger.channelAccount('transfer'), Ledger.cardBank);
      expect(Ledger.channelAccount('card'), Ledger.cardBank);
    });

    test('an unknown channel falls back to cash rather than failing', () {
      expect(Ledger.channelAccount('barter'), Ledger.cash);
    });
  });

  group('signing out', () {
    late Database db;
    late Directory tmp;

    setUp(() async {
      tmp = Directory.systemTemp.createTempSync('tp_out_');
      db = await databaseFactoryFfi.openDatabase(
        '${tmp.path}/test.db',
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, _) =>
              PosCoreSchema.create(d, productSalt: 'test_product'),
          onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
        ),
      );
      Session.instance
        ..staffId = 1
        ..username = 'amina'
        ..role = 'manager'
        ..shiftId = await db.insert('shifts', {
          'staff_id': 1,
          'username': 'amina',
          'login_at': DateTime.now().toIso8601String(),
        });
    });

    tearDown(() async {
      Session.instance.clear();
      await db.close();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test('closes the shift it opened', () async {
      // The bug this exists to stop coming back: seven products signed out by
      // clearing the session and navigating away, so every shift stayed open
      // for ever and the drawer reconciliation was grouped by a shift that
      // never ended.
      await Session.instance.signOut(db);

      final rows = await db.query('shifts');
      expect(rows, hasLength(1));
      expect(rows.first['logout_at'], isNotNull);
    });

    test('records who left', () async {
      await Session.instance.signOut(db);
      final rows = await db.query(
        'audit_log',
        where: 'action = ?',
        whereArgs: ['sign-out'],
      );
      expect(rows, hasLength(1));
      expect(rows.first['operator'], 'amina');
    });

    test('forgets the operator', () async {
      await Session.instance.signOut(db);
      expect(Session.instance.isLoggedIn, isFalse);
      expect(Session.instance.username, isEmpty);
    });

    test('does not reopen and re-close an already closed shift', () async {
      await Session.instance.signOut(db);
      final first = (await db.query('shifts')).first['logout_at'];

      // Signing out twice is a double-tap, not a second shift.
      await Session.instance.signOut(db);
      expect((await db.query('shifts')).first['logout_at'], first);
    });

    test('still signs out when there was no shift to close', () async {
      // A product that never opens a shift, or a session restored without
      // one, must still be able to leave the till.
      Session.instance.shiftId = null;
      await Session.instance.signOut(db);
      expect(Session.instance.isLoggedIn, isFalse);
    });
  });

  group('core schema and ledger', () {
    late Database db;
    late Directory tmp;

    setUp(() async {
      tmp = Directory.systemTemp.createTempSync('tp_');
      db = await databaseFactoryFfi.openDatabase(
        '${tmp.path}/test.db',
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, _) =>
              PosCoreSchema.create(d, productSalt: 'test_product'),
          onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
        ),
      );
      Ledger.configure(database: () async => db, vatRate: () => 18);
    });

    tearDown(() async {
      await db.close();
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test('seeds the chart of accounts', () async {
      final rows = await db.query('accounts');
      expect(rows, hasLength(Ledger.chartOfAccounts.length));
      final codes = rows.map((r) => r['code']).toSet();
      expect(codes, contains(Ledger.cash));
      expect(codes, contains(Ledger.salesRevenue));
    });

    test('installs one manager so a fresh install can be signed into', () async {
      final rows = await db.query('staff');
      expect(rows, hasLength(1));
      expect(rows.first['role'], 'manager');
      expect(
        rows.first['password_hash'],
        PosCoreSchema.hashPassword('test_product', 'manager'),
      );
    });

    test('posts a balanced journal', () async {
      final id = await Ledger.post(
        type: 'test',
        ref: 'T-1',
        memo: 'a balanced entry',
        operator: 'manager',
        lines: [
          {'account': Ledger.cash, 'debit': 1000.0, 'credit': 0.0},
          {'account': Ledger.salesRevenue, 'debit': 0.0, 'credit': 1000.0},
        ],
      );
      expect(id, greaterThan(0));

      final lines = await db.query('journal_lines', where: 'entry_id = ?', whereArgs: [id]);
      expect(lines, hasLength(2));
    });

    test('refuses an unbalanced journal rather than corrupting the books',
        () async {
      // The single most important invariant in the whole ledger: if this ever
      // stops throwing, every downstream figure silently becomes fiction.
      await expectLater(
        Ledger.post(
          type: 'test',
          ref: 'T-2',
          memo: 'debits do not equal credits',
          operator: 'manager',
          lines: [
            {'account': Ledger.cash, 'debit': 1000.0, 'credit': 0.0},
            {'account': Ledger.salesRevenue, 'debit': 0.0, 'credit': 400.0},
          ],
        ),
        throwsStateError,
      );

      expect(await db.query('journal_entries'), isEmpty);
    });

    test('writes nothing at all when a post is rejected', () async {
      try {
        await Ledger.post(
          type: 'test',
          ref: 'T-3',
          memo: 'unbalanced',
          operator: 'manager',
          lines: [
            {'account': Ledger.cash, 'debit': 5.0, 'credit': 0.0},
          ],
        );
      } catch (_) {}
      expect(await db.query('journal_lines'), isEmpty);
    });

    test('a trial balance of a balanced book nets to zero', () async {
      await Ledger.post(
        type: 'test',
        ref: 'T-4',
        memo: 'sale',
        operator: 'manager',
        lines: [
          {'account': Ledger.cash, 'debit': 2500.0, 'credit': 0.0},
          {'account': Ledger.salesRevenue, 'debit': 0.0, 'credit': 2500.0},
        ],
      );

      final balances = await Ledger.trialBalance();
      final net = balances.fold<double>(
        0,
        (sum, b) => sum + b.debit - b.credit,
      );
      expect(net.abs(), lessThan(0.01));
    });

    test('the audit trail records who did what', () async {
      await PosCoreSchema.audit(
        db,
        operator: 'manager',
        action: 'sign-in',
        details: 'from the front desk',
      );
      final rows = await db.query('audit_log');
      expect(rows, hasLength(1));
      expect(rows.first['operator'], 'manager');
      expect(rows.first['action'], 'sign-in');
    });
  });

  group('Ledger without configure()', () {
    test('says so instead of failing obscurely', () async {
      Ledger.configure(
        database: () => throw StateError('Ledger.configure() was never called'),
        vatRate: () => 0,
      );
      await expectLater(
        Ledger.post(
          type: 't',
          ref: 'r',
          memo: 'm',
          operator: 'o',
          lines: [
            {'account': Ledger.cash, 'debit': 1.0, 'credit': 0.0},
            {'account': Ledger.salesRevenue, 'debit': 0.0, 'credit': 1.0},
          ],
        ),
        throwsStateError,
      );
    });
  });
}

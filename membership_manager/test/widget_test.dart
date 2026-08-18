import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:membership_manager/db/membership_manager_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

void main() {
  late Directory tmp;
  final db = MembershipDatabase.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    databaseFactory = databaseFactoryFfi;
    tmp = Directory.systemTemp.createTempSync('mem_');
    MembershipDatabase.debugDatabasePath = '${tmp.path}/test.db';
    Ledger.configure(database: () => db.db, vatRate: () => 0);
  });

  tearDown(() async {
    await db.close();
    MembershipDatabase.debugDatabasePath = null;
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  group('setup', () {
    test('rejects nonsense plans and members', () async {
      await expectLater(db.addPlan('  ', 100, 30), throwsArgumentError);
      await expectLater(db.addPlan('Gold', -1, 30), throwsArgumentError);
      await expectLater(db.addPlan('Gold', 100, 0), throwsArgumentError);
      await expectLater(db.addMember(memberNo: '', name: 'Ada'), throwsArgumentError);
      await expectLater(db.addMember(memberNo: 'M1', name: ' '), throwsArgumentError);
    });

    test('member numbers are unique', () async {
      await db.addMember(memberNo: 'M1', name: 'Ada');
      await expectLater(
        db.addMember(memberNo: 'M1', name: 'Grace'),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('membership periods', () {
    late int memberId;
    late int monthly;

    setUp(() async {
      memberId = await db.addMember(memberNo: 'M1', name: 'Ada Byron');
      monthly = await db.addPlan('Monthly', 120000, 30);
    });

    test('a new member is not current until they buy something', () async {
      expect(await db.isCurrent(memberId), isFalse);
      expect(await db.expiryFor(memberId), isNull);
    });

    test('buying a plan makes them current for its length', () async {
      final start = DateTime(2026, 8, 18);
      final result = await db.sellPlan(
        memberId: memberId,
        planId: monthly,
        method: 'cash',
        operator: 'manager',
        on: start,
      );
      expect(result.endsOn, DateTime(2026, 9, 17));
      expect(await db.isCurrent(memberId, on: DateTime(2026, 9, 1)), isTrue);
      expect(await db.isCurrent(memberId, on: DateTime(2026, 9, 30)), isFalse);
    });

    test('renewing early extends from the expiry, not from today', () async {
      // Somebody who renews a week early must not lose that week — that is a
      // refund request and a bad review.
      final start = DateTime(2026, 8, 1);
      await db.sellPlan(
        memberId: memberId,
        planId: monthly,
        method: 'cash',
        operator: 'manager',
        on: start,
      );
      final second = await db.sellPlan(
        memberId: memberId,
        planId: monthly,
        method: 'cash',
        operator: 'manager',
        on: DateTime(2026, 8, 25), // six days early
      );
      expect(second.endsOn, DateTime(2026, 9, 30));
    });

    test('renewing after lapsing starts today, not backdated', () async {
      // Backdating would sell them time they cannot use.
      await db.sellPlan(
        memberId: memberId,
        planId: monthly,
        method: 'cash',
        operator: 'manager',
        on: DateTime(2026, 1, 1),
      );
      final second = await db.sellPlan(
        memberId: memberId,
        planId: monthly,
        method: 'cash',
        operator: 'manager',
        on: DateTime(2026, 6, 1),
      );
      expect(second.endsOn, DateTime(2026, 7, 1));
    });

    test('expiry day itself still counts as current', () async {
      final result = await db.sellPlan(
        memberId: memberId,
        planId: monthly,
        method: 'cash',
        operator: 'manager',
        on: DateTime(2026, 8, 18),
      );
      expect(await db.isCurrent(memberId, on: result.endsOn), isTrue);
    });

    test('an unknown plan is refused', () async {
      await expectLater(
        db.sellPlan(
          memberId: memberId,
          planId: 9999,
          method: 'cash',
          operator: 'manager',
        ),
        throwsArgumentError,
      );
    });

    test('selling a plan posts a balanced journal', () async {
      await db.sellPlan(
        memberId: memberId,
        planId: monthly,
        method: 'mobile',
        operator: 'manager',
      );
      final balances = await Ledger.trialBalance();
      final net = balances.fold<double>(0, (s, b) => s + b.debit - b.credit);
      expect(net.abs(), lessThan(0.01));
      final mobile = balances.firstWhere((b) => b.code == Ledger.mobileMoney);
      expect(mobile.debit, 120000.0);
    });
  });

  group('check-in', () {
    test('a lapsed member is refused, and the refusal is recorded', () async {
      // Who keeps being turned away is exactly what the front desk needs to
      // see, so a refusal is data, not just a "no".
      final id = await db.addMember(memberNo: 'M1', name: 'Ada');
      expect(await db.checkIn(id), isFalse);

      final recent = await db.recentCheckIns();
      expect(recent, hasLength(1));
      expect(recent.first['allowed'], 0);
    });

    test('a current member is let in', () async {
      final id = await db.addMember(memberNo: 'M1', name: 'Ada');
      final plan = await db.addPlan('Monthly', 100, 30);
      await db.sellPlan(
        memberId: id,
        planId: plan,
        method: 'cash',
        operator: 'manager',
      );
      expect(await db.checkIn(id), isTrue);
    });
  });

  group('renewal chase list', () {
    test('picks up members lapsing inside the window', () async {
      final soon = await db.addMember(memberNo: 'M1', name: 'Lapsing Soon');
      final later = await db.addMember(memberNo: 'M2', name: 'Fine For Now');
      final short = await db.addPlan('Short', 100, 3);
      final long = await db.addPlan('Long', 100, 90);

      await db.sellPlan(
        memberId: soon,
        planId: short,
        method: 'cash',
        operator: 'manager',
      );
      await db.sellPlan(
        memberId: later,
        planId: long,
        method: 'cash',
        operator: 'manager',
      );

      final chase = await db.expiringSoon(days: 7);
      expect(chase, hasLength(1));
      expect(chase.first['name'], 'Lapsing Soon');
    });

    test('a member who never subscribed is not on the chase list', () async {
      // They have nothing to renew; they belong on a sales list instead.
      await db.addMember(memberNo: 'M1', name: 'Never Paid');
      expect(await db.expiringSoon(days: 30), isEmpty);
    });
  });
}

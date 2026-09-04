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
      expect((await db.checkIn(id)).allowed, isFalse);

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
      expect((await db.checkIn(id)).allowed, isTrue);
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

    test('the forward windows do not drag in old lapses', () async {
      // The three tabs on the Renewals screen have to partition the members,
      // not nest inside one another. Without a floor on the window, every
      // forward-looking tab also returned the whole history of lapses, so
      // "Next 7 days" listed people who had gone six months earlier — the one
      // thing a chase list must not do is bury today's calls under last
      // year's.
      final ancient = await db.addMember(memberNo: 'M1', name: 'Long Gone');
      final soon = await db.addMember(memberNo: 'M2', name: 'Lapsing Soon');
      final plan = await db.addPlan('Monthly', 100, 30);

      await db.sellPlan(
        memberId: ancient,
        planId: plan,
        method: 'cash',
        operator: 'manager',
        on: DateTime.now().subtract(const Duration(days: 200)),
      );
      await db.sellPlan(
        memberId: soon,
        planId: plan,
        method: 'cash',
        operator: 'manager',
        on: DateTime.now().subtract(const Duration(days: 27)),
      );

      expect(
        (await db.expiringSoon(days: 7)).map((r) => r['name']),
        ['Lapsing Soon'],
      );
      expect(
        (await db.expiringSoon(days: 30)).map((r) => r['name']),
        ['Lapsing Soon'],
      );
      // And the backward-looking tab keeps the one the others now exclude.
      expect(
        (await db.expiringSoon(days: 0)).map((r) => r['name']),
        ['Long Gone'],
      );
    });

    test('a member who never subscribed is not on the chase list', () async {
      // They have nothing to renew; they belong on a sales list instead.
      await db.addMember(memberNo: 'M1', name: 'Never Paid');
      expect(await db.expiringSoon(days: 30), isEmpty);
    });
  });

  group('holds', () {
    Future<(int memberId, int planId)> subscribed() async {
      final planId = await db.addPlan('Monthly', 100000, 30);
      final memberId = await db.addMember(memberNo: 'M1', name: 'Ada Byron');
      await db.sellPlan(
        memberId: memberId,
        planId: planId,
        method: 'cash',
        operator: 'desk',
      );
      return (memberId, planId);
    }

    test('daysHeld counts whole days and never goes negative', () {
      // The arithmetic the whole feature turns on. Getting it wrong either
      // sells a member days they did not buy or quietly takes days they paid
      // for, and both are the sort of thing a member notices and the gym does
      // not.
      expect(
        MembershipDatabase.daysHeld(DateTime(2026, 8, 1), DateTime(2026, 8, 8)),
        7,
      );
      // Same day is zero days, not one.
      expect(
        MembershipDatabase.daysHeld(DateTime(2026, 8, 1), DateTime(2026, 8, 1)),
        0,
      );
      // Times of day are irrelevant; only whole days count.
      expect(
        MembershipDatabase.daysHeld(
          DateTime(2026, 8, 1, 23, 59),
          DateTime(2026, 8, 2, 0, 1),
        ),
        1,
      );
      // Lifting a hold that has not started yet gives nothing back.
      expect(
        MembershipDatabase.daysHeld(DateTime(2026, 8, 8), DateTime(2026, 8, 1)),
        0,
      );
    });

    test('a hold has to end after it starts', () async {
      final (memberId, _) = await subscribed();
      await expectLater(
        db.holdMembership(
          memberId: memberId,
          startedOn: DateTime(2026, 8, 10),
          endsOn: DateTime(2026, 8, 10),
        ),
        throwsArgumentError,
      );
    });

    test('overlapping holds are refused', () async {
      // Two holds over the same dates would each extend the expiry for days
      // the member only lost once, which is free membership by accident.
      final (memberId, _) = await subscribed();
      await db.holdMembership(
        memberId: memberId,
        startedOn: DateTime(2026, 8, 1),
        endsOn: DateTime(2026, 8, 31),
      );
      await expectLater(
        db.holdMembership(
          memberId: memberId,
          startedOn: DateTime(2026, 8, 15),
          endsOn: DateTime(2026, 9, 15),
        ),
        throwsArgumentError,
      );
    });

    test('coming back early gives back only the days actually paused',
        () async {
      // Booked for a month, back after a week: the member gets a week. This is
      // the case a flag on the subscription cannot express at all.
      final (memberId, _) = await subscribed();
      final before = await db.expiryFor(memberId);

      final holdId = await db.holdMembership(
        memberId: memberId,
        startedOn: DateTime(2026, 8, 1),
        endsOn: DateTime(2026, 8, 31),
      );
      final days = await db.liftHold(
        holdId: holdId,
        on: DateTime(2026, 8, 8),
        operator: 'desk',
      );

      expect(days, 7);
      final after = await db.expiryFor(memberId);
      expect(after!.difference(before!).inDays, 7);
    });

    test('a hold cannot be lifted twice', () async {
      final (memberId, _) = await subscribed();
      final holdId = await db.holdMembership(
        memberId: memberId,
        startedOn: DateTime(2026, 8, 1),
        endsOn: DateTime(2026, 8, 31),
      );
      await db.liftHold(
        holdId: holdId,
        on: DateTime(2026, 8, 8),
        operator: 'desk',
      );
      await expectLater(
        db.liftHold(
          holdId: holdId,
          on: DateTime(2026, 8, 9),
          operator: 'desk',
        ),
        throwsArgumentError,
      );
    });

    test('a paused member is refused at the door, with a reason', () async {
      // "Not allowed" leaves the desk unable to answer the next question. On
      // hold and lapsed are different conversations: one needs the hold
      // lifting, the other needs to buy a plan.
      final (memberId, _) = await subscribed();
      await db.holdMembership(
        memberId: memberId,
        startedOn: DateTime(2026, 8, 1),
        endsOn: DateTime(2026, 8, 31),
      );

      final decision = await db.checkIn(memberId, at: DateTime(2026, 8, 10));
      expect(decision.allowed, isFalse);
      expect(decision.isOnHold, isTrue);
      expect(decision.holdEndsOn, DateTime(2026, 8, 31));
    });

    test('a lapsed member is refused differently', () async {
      final planId = await db.addPlan('Monthly', 100000, 30);
      final memberId = await db.addMember(memberNo: 'M2', name: 'Grace');
      await db.sellPlan(
        memberId: memberId,
        planId: planId,
        method: 'cash',
        operator: 'desk',
        on: DateTime(2026, 1, 1),
      );

      final decision = await db.checkIn(memberId, at: DateTime(2026, 8, 10));
      expect(decision.allowed, isFalse);
      expect(decision.isOnHold, isFalse);
      expect(decision.reason, contains('lapsed'));
    });

    test('the door still opens for everyone else', () async {
      final (memberId, _) = await subscribed();
      final decision = await db.checkIn(memberId);
      expect(decision.allowed, isTrue);
    });

    test('a paused member is off the renewal chase list', () async {
      // Ringing somebody about a renewal after they told you they were
      // pausing is how a pause turns into a cancellation.
      final planId = await db.addPlan('Weekly', 30000, 3);
      final memberId = await db.addMember(memberNo: 'M3', name: 'Ada');
      await db.sellPlan(
        memberId: memberId,
        planId: planId,
        method: 'cash',
        operator: 'desk',
      );

      expect(
        (await db.expiringSoon(days: 7)).map((r) => r['id']),
        contains(memberId),
      );

      final today = DateTime.now();
      await db.holdMembership(
        memberId: memberId,
        startedOn: today.subtract(const Duration(days: 1)),
        endsOn: today.add(const Duration(days: 30)),
      );

      expect(
        (await db.expiringSoon(days: 7)).map((r) => r['id']),
        isNot(contains(memberId)),
      );
    });
  });

  group('at-risk members', () {
    /// Records [count] visits, [everyDays] apart, ending [endingDaysAgo] ago.
    Future<void> visits(
      int memberId, {
      required int count,
      required int everyDays,
      required int endingDaysAgo,
      required DateTime now,
    }) async {
      for (var i = 0; i < count; i++) {
        await (await db.db).insert('check_ins', {
          'member_id': memberId,
          'at': now
              .subtract(Duration(days: endingDaysAgo + i * everyDays))
              .toIso8601String(),
          'allowed': 1,
        });
      }
    }

    Future<int> paidUpMember(String no, String name, DateTime now) async {
      final planId = await db.addPlan('Annual $no', 900000, 365);
      final memberId = await db.addMember(memberNo: no, name: name);
      await db.sellPlan(
        memberId: memberId,
        planId: planId,
        method: 'cash',
        operator: 'desk',
        on: now.subtract(const Duration(days: 100)),
      );
      return memberId;
    }

    test('catches a regular who has stopped coming', () async {
      final now = DateTime(2026, 8, 18);
      final memberId = await paidUpMember('M1', 'Ada Byron', now);
      // Was in twice a week for six weeks, then nothing for a month.
      await visits(
        memberId,
        count: 12,
        everyDays: 3,
        endingDaysAgo: 30,
        now: now,
      );

      final atRisk = await db.atRiskMembers(quietDays: 21, asAt: now);
      expect(atRisk, hasLength(1));
      expect(atRisk.single.name, 'Ada Byron');
      expect(atRisk.single.quietForDays, 30);
      expect(atRisk.single.visitsEarlier, greaterThan(0));
      expect(atRisk.single.visitsRecent, lessThan(atRisk.single.visitsEarlier));
    });

    test('leaves alone somebody who was never a regular', () async {
      // The half that makes the list worth reading. A member who has always
      // come twice in six weeks is not at risk for having missed a fortnight,
      // and a report that says they are gets ignored within a week.
      final now = DateTime(2026, 8, 18);
      final memberId = await paidUpMember('M2', 'Occasional Joe', now);
      await visits(
        memberId,
        count: 2,
        everyDays: 40,
        endingDaysAgo: 25,
        now: now,
      );

      expect(await db.atRiskMembers(quietDays: 21, asAt: now), isEmpty);
    });

    test('leaves alone somebody who came in yesterday', () async {
      final now = DateTime(2026, 8, 18);
      final memberId = await paidUpMember('M3', 'Still Here', now);
      await visits(
        memberId,
        count: 12,
        everyDays: 3,
        endingDaysAgo: 1,
        now: now,
      );

      expect(await db.atRiskMembers(quietDays: 21, asAt: now), isEmpty);
    });

    test('leaves alone somebody who is on hold', () async {
      // They told the gym they were going, which is the opposite of drifting
      // away — and chasing them about it is exactly the wrong move.
      final now = DateTime(2026, 8, 18);
      final memberId = await paidUpMember('M4', 'On Holiday', now);
      await visits(
        memberId,
        count: 12,
        everyDays: 3,
        endingDaysAgo: 30,
        now: now,
      );
      await db.holdMembership(
        memberId: memberId,
        startedOn: now.subtract(const Duration(days: 30)),
        endsOn: now.add(const Duration(days: 30)),
      );

      expect(await db.atRiskMembers(quietDays: 21, asAt: now), isEmpty);
    });

    test('leaves alone somebody whose membership has already lapsed',
        () async {
      // They are a renewal problem, not a retention one, and they are already
      // on the chase list. Naming them twice makes both lists worse.
      final now = DateTime(2026, 8, 18);
      final planId = await db.addPlan('Monthly', 100000, 30);
      final memberId = await db.addMember(memberNo: 'M5', name: 'Long Gone');
      await db.sellPlan(
        memberId: memberId,
        planId: planId,
        method: 'cash',
        operator: 'desk',
        on: now.subtract(const Duration(days: 200)),
      );
      await visits(
        memberId,
        count: 12,
        everyDays: 3,
        endingDaysAgo: 30,
        now: now,
      );

      expect(await db.atRiskMembers(quietDays: 21, asAt: now), isEmpty);
    });
  });

  group('photographs', () {
    test('a member can be given a photograph, and have it taken away',
        () async {
      // Optional throughout, and blank is the normal case: a club that
      // photographs nobody must work exactly as it does now.
      final id = await db.addMember(memberNo: 'M001', name: 'Grace Nakato');
      expect((await db.members()).single['photo_path'], isNull);

      await db.setMemberPhoto(id, '/photos/member_$id.png');
      expect((await db.members()).single['photo_path'], '/photos/member_$id.png');

      await db.setMemberPhoto(id, null);
      expect((await db.members()).single['photo_path'], isNull);
    });

    test('the front desk gets the photograph in the list it searches',
        () async {
      // The one that earns the feature. Checking somebody in is identity work:
      // the desk is deciding whether the person in front of them is the person
      // whose subscription is paid, and a name on a screen does not settle it.
      // If the search did not carry the column, every row would need a second
      // query to draw one tile.
      final id = await db.addMember(memberNo: 'M001', name: 'Grace Nakato');
      await db.setMemberPhoto(id, '/photos/member_$id.png');
      expect((await db.members(query: 'Grace')).single['photo_path'],
          '/photos/member_$id.png');
    });

    test('a v2 club gains photographs without losing its members', () async {
      final id = await db.addMember(
        memberNo: 'M001',
        name: 'Grace Nakato',
        phone: '0771111111',
      );

      final raw = await db.db;
      await raw.execute('ALTER TABLE members DROP COLUMN photo_path');
      await raw.execute('PRAGMA user_version = 2');
      await db.close();

      // Reopening runs the migration for real.
      final back = (await db.members()).single;
      expect(back['name'], 'Grace Nakato',
          reason: 'the membership that existed before the upgrade must survive');
      expect(back['phone'], '0771111111');
      expect(back['photo_path'], isNull);

      await db.setMemberPhoto(id, '/photos/member_$id.png');
      expect((await db.members()).single['photo_path'], '/photos/member_$id.png');
    });
  });

  group('schema migration', () {
    test('a v1 club keeps its subscriptions and gains holds', () async {
      final path = '${tmp.path}/legacy.db';
      final legacy = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, _) async {
            await PosCoreSchema.create(d, productSalt: 'membership_manager');
            await d.execute(
              'CREATE TABLE plans('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL UNIQUE,'
              'price REAL NOT NULL,'
              'days INTEGER NOT NULL,'
              'active INTEGER NOT NULL DEFAULT 1)',
            );
            await d.execute(
              'CREATE TABLE members('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'member_no TEXT NOT NULL UNIQUE,'
              'name TEXT NOT NULL,'
              "phone TEXT NOT NULL DEFAULT '',"
              'joined_at TEXT NOT NULL,'
              'active INTEGER NOT NULL DEFAULT 1)',
            );
            await d.execute(
              'CREATE TABLE subscriptions('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'member_id INTEGER NOT NULL REFERENCES members(id),'
              'plan_id INTEGER NOT NULL REFERENCES plans(id),'
              'starts_on TEXT NOT NULL,'
              'ends_on TEXT NOT NULL,'
              'price REAL NOT NULL,'
              'created_at TEXT NOT NULL)',
            );
            await d.execute(
              'CREATE TABLE payments('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'member_id INTEGER NOT NULL REFERENCES members(id),'
              'subscription_id INTEGER REFERENCES subscriptions(id),'
              'receipt_no TEXT NOT NULL,'
              'amount REAL NOT NULL,'
              "method TEXT NOT NULL CHECK(method IN ('cash','mobile','bank')),"
              'operator TEXT NOT NULL,'
              'at TEXT NOT NULL)',
            );
            await d.execute(
              'CREATE TABLE check_ins('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'member_id INTEGER NOT NULL REFERENCES members(id),'
              'at TEXT NOT NULL,'
              'allowed INTEGER NOT NULL)',
            );

            final now = DateTime.now();
            await d.insert('plans', {
              'name': 'Monthly',
              'price': 100000,
              'days': 30,
              'active': 1,
            });
            await d.insert('members', {
              'member_no': 'M1',
              'name': 'Ada Byron',
              'joined_at': now.toIso8601String(),
              'active': 1,
            });
            await d.insert('subscriptions', {
              'member_id': 1,
              'plan_id': 1,
              'starts_on': DateTime(now.year, now.month, now.day)
                  .toIso8601String(),
              'ends_on':
                  DateTime(now.year, now.month, now.day + 30).toIso8601String(),
              'price': 100000,
              'created_at': now.toIso8601String(),
            });
          },
        ),
      );
      await legacy.close();

      MembershipDatabase.debugDatabasePath = path;

      // The membership somebody paid for survived.
      expect((await db.members()).single['name'], 'Ada Byron');
      expect(await db.isCurrent(1), isTrue);

      // And the new table works, not merely exists.
      final holdId = await db.holdMembership(
        memberId: 1,
        startedOn: DateTime.now(),
        endsOn: DateTime.now().add(const Duration(days: 14)),
      );
      expect(await db.activeHold(1), isNotNull);
      expect(
        await db.liftHold(
          holdId: holdId,
          on: DateTime.now().add(const Duration(days: 3)),
          operator: 'desk',
        ),
        3,
      );
    });
  });

}

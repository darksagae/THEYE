import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:property_manager/db/property_manager_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

void main() {
  late Directory tmp;
  final db = PropertyDatabase.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    databaseFactory = databaseFactoryFfi;
    tmp = Directory.systemTemp.createTempSync('prop_');
    PropertyDatabase.debugDatabasePath = '${tmp.path}/test.db';
    Ledger.configure(database: () => db.db, vatRate: () => 0);
  });

  tearDown(() async {
    await db.close();
    PropertyDatabase.debugDatabasePath = null;
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  Future<(int unitId, int tenantId)> seed() async {
    final propertyId = await db.addProperty('Bugolobi Flats');
    final unitId = await db.addUnit(propertyId, 'A1', 800000);
    final tenantId = await db.addTenant('Ada Byron', phone: '0700000000');
    return (unitId, tenantId);
  }

  group('setup', () {
    test('rejects blank names and negative rent', () async {
      await expectLater(db.addProperty('  '), throwsArgumentError);
      final id = await db.addProperty('Block A');
      await expectLater(db.addUnit(id, '  ', 100), throwsArgumentError);
      await expectLater(db.addUnit(id, 'A1', -5), throwsArgumentError);
      await expectLater(db.addTenant(''), throwsArgumentError);
    });

    test('a unit label is unique within its property', () async {
      final id = await db.addProperty('Block A');
      await db.addUnit(id, 'A1', 100);
      await expectLater(
        db.addUnit(id, 'A1', 200),
        throwsA(isA<DatabaseException>()),
      );
    });
  });

  group('leases', () {
    test('one unit cannot have two live leases', () async {
      // Two tenants on one unit is always a data-entry mistake, and it makes
      // every arrears figure for that unit meaningless.
      final (unitId, tenantId) = await seed();
      await db.startLease(unitId: unitId, tenantId: tenantId, rent: 800000);

      final other = await db.addTenant('Grace Hopper');
      await expectLater(
        db.startLease(unitId: unitId, tenantId: other, rent: 800000),
        throwsArgumentError,
      );
    });

    test('a unit can be re-let once the lease ends', () async {
      final (unitId, tenantId) = await seed();
      final leaseId = await db.startLease(
        unitId: unitId,
        tenantId: tenantId,
        rent: 800000,
      );
      await db.endLease(leaseId);

      final other = await db.addTenant('Grace Hopper');
      final second = await db.startLease(
        unitId: unitId,
        tenantId: other,
        rent: 900000,
      );
      expect(second, greaterThan(0));
      expect(await db.activeLeases(), hasLength(1));
    });

    test('rent must be positive', () async {
      final (unitId, tenantId) = await seed();
      await expectLater(
        db.startLease(unitId: unitId, tenantId: tenantId, rent: 0),
        throwsArgumentError,
      );
    });
  });

  group('rent', () {
    late int leaseId;

    setUp(() async {
      final (unitId, tenantId) = await seed();
      leaseId = await db.startLease(
        unitId: unitId,
        tenantId: tenantId,
        rent: 800000,
      );
    });

    test('raising the same month twice does not double the charge', () async {
      // Running a month-end twice is normal operator behaviour, not an error,
      // and it must not invent arrears out of nothing.
      await db.raiseRent(leaseId, '2026-08');
      await db.raiseRent(leaseId, '2026-08');
      expect(await db.chargedOn(leaseId), 800000.0);
    });

    test('arrears is charged minus paid', () async {
      await db.raiseRent(leaseId, '2026-08');
      await db.raiseRent(leaseId, '2026-09');
      expect(await db.arrearsOn(leaseId), 1600000.0);

      await db.takeRent(
        leaseId: leaseId,
        amount: 600000,
        method: 'cash',
        operator: 'manager',
      );
      expect(await db.arrearsOn(leaseId), 1000000.0);
    });

    test('rent charged follows the lease, not the unit', () async {
      // Raising a unit's advertised rent must not rewrite what a sitting
      // tenant already owes.
      await db.raiseRent(leaseId, '2026-08');
      final d = await db.db;
      await d.update('units', {'rent': 5000000.0});
      await db.raiseRent(leaseId, '2026-09');
      expect(await db.chargedOn(leaseId), 1600000.0);
    });

    test('taking rent posts a balanced journal', () async {
      await db.raiseRent(leaseId, '2026-08');
      await db.takeRent(
        leaseId: leaseId,
        amount: 800000,
        method: 'bank',
        operator: 'manager',
      );

      final balances = await Ledger.trialBalance();
      final net = balances.fold<double>(0, (s, b) => s + b.debit - b.credit);
      expect(net.abs(), lessThan(0.01));

      final bank = balances.firstWhere((b) => b.code == Ledger.cardBank);
      expect(bank.debit, 800000.0);
    });

    test('refuses a zero payment', () async {
      await expectLater(
        db.takeRent(
          leaseId: leaseId,
          amount: 0,
          method: 'cash',
          operator: 'manager',
        ),
        throwsArgumentError,
      );
    });
  });

  group('maintenance', () {
    test('a ticket needs a description', () async {
      final (unitId, _) = await seed();
      await expectLater(
        db.raiseTicket(unitId: unitId, summary: '   '),
        throwsArgumentError,
      );
    });

    test('urgent tickets sort to the top', () async {
      final (unitId, _) = await seed();
      await db.raiseTicket(unitId: unitId, summary: 'Repaint', priority: 'low');
      await db.raiseTicket(
        unitId: unitId,
        summary: 'Burst pipe',
        priority: 'urgent',
      );
      final tickets = await db.tickets();
      expect(tickets.first['summary'], 'Burst pipe');
    });

    test('closing a ticket takes it off the open list', () async {
      final (unitId, _) = await seed();
      final id = await db.raiseTicket(unitId: unitId, summary: 'Burst pipe');
      await db.setTicketStatus(id, 'done', cost: 120000);

      expect(await db.tickets(openOnly: true), isEmpty);
      final all = await db.tickets(openOnly: false);
      expect(all, hasLength(1));
      expect(all.first['cost'], 120000.0);
      expect(all.first['closed_at'], isNotNull);
    });
  });
}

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

  group('period parsing', () {
    test('declines to guess at anything that is not a real period', () {
      // `period` is free text in the schema and always has been. An agent who
      // typed "August" must not get a due date the software invented and a
      // charge raised against it.
      expect(PropertyDatabase.periodEnd('August'), isNull);
      expect(PropertyDatabase.periodEnd('2026-13'), isNull);
      expect(PropertyDatabase.periodEnd(''), isNull);
      expect(PropertyDatabase.periodEnd('2026-08'), DateTime(2026, 8, 31));
      // February, and a leap February, are the two this always gets wrong.
      expect(PropertyDatabase.periodEnd('2026-02'), DateTime(2026, 2, 28));
      expect(PropertyDatabase.periodEnd('2024-02'), DateTime(2024, 2, 29));
    });
  });

  group('late fees', () {
    Future<int> overdueLease({String period = '2026-06'}) async {
      final (unitId, tenantId) = await seed();
      final leaseId = await db.startLease(
        unitId: unitId,
        tenantId: tenantId,
        rent: 800000,
      );
      await db.raiseRent(leaseId, period);
      return leaseId;
    }

    test('a rule cannot be a negative charge or an impossible percentage',
        () async {
      await expectLater(db.setLateFeeRule(graceDays: -1), throwsArgumentError);
      await expectLater(
        db.setLateFeeRule(fixedAmount: -1),
        throwsArgumentError,
      );
      await expectLater(db.setLateFeeRule(percent: 140), throwsArgumentError);
    });

    test('nothing is due inside the grace window', () async {
      final leaseId = await overdueLease();
      await db.setLateFeeRule(graceDays: 5, fixedAmount: 20000);

      // 30 June + 5 days grace: the 4th is still inside it.
      expect(
        await db.pendingLateFees(asAt: DateTime(2026, 7, 4)),
        isEmpty,
      );
      expect(await db.arrearsOn(leaseId), 800000);
    });

    test('a fee falls due once the grace window has passed', () async {
      await overdueLease();
      await db.setLateFeeRule(graceDays: 5, fixedAmount: 20000, percent: 1);

      final pending = await db.pendingLateFees(asAt: DateTime(2026, 7, 10));
      expect(pending, hasLength(1));
      // Fixed plus percentage: agreements routinely read as both.
      expect(pending.single.amount, 20000 + 8000);
      expect(pending.single.period, '2026-06');
      expect(pending.single.tenant, 'Ada Byron');
    });

    test('previewing charges nothing at all', () async {
      // The whole design: a charge the software invented and applied on its
      // own is the fastest way to lose a tenant's trust and an agent's.
      final leaseId = await overdueLease();
      await db.setLateFeeRule(graceDays: 5, fixedAmount: 20000);

      await db.pendingLateFees(asAt: DateTime(2026, 7, 10));
      expect(await db.arrearsOn(leaseId), 800000);
    });

    test('applying twice does not double what a tenant owes', () async {
      final leaseId = await overdueLease();
      await db.setLateFeeRule(graceDays: 5, fixedAmount: 20000);

      final first = await db.applyLateFees(
        asAt: DateTime(2026, 7, 10),
        operator: 'agent',
      );
      final second = await db.applyLateFees(
        asAt: DateTime(2026, 7, 10),
        operator: 'agent',
      );

      expect(first, 1);
      expect(second, 0);
      expect(await db.arrearsOn(leaseId), 820000);
    });

    test('a paid period never attracts a fee', () async {
      final leaseId = await overdueLease();
      await db.setLateFeeRule(graceDays: 5, fixedAmount: 20000);
      await db.takeRent(
        leaseId: leaseId,
        amount: 800000,
        method: 'bank',
        operator: 'agent',
      );

      expect(await db.pendingLateFees(asAt: DateTime(2026, 7, 10)), isEmpty);
    });

    test('payments are spent against the oldest debt first', () async {
      // How a running arrears balance actually behaves. A tenant who paid one
      // month's rent late owes a fee on that month and not on the next one
      // they have not reached yet.
      final (unitId, tenantId) = await seed();
      final leaseId = await db.startLease(
        unitId: unitId,
        tenantId: tenantId,
        rent: 800000,
      );
      await db.raiseRent(leaseId, '2026-05');
      await db.raiseRent(leaseId, '2026-06');
      await db.setLateFeeRule(graceDays: 5, fixedAmount: 20000);
      await db.takeRent(
        leaseId: leaseId,
        amount: 800000,
        method: 'cash',
        operator: 'agent',
      );

      final pending = await db.pendingLateFees(asAt: DateTime(2026, 7, 10));
      expect(pending, hasLength(1));
      expect(pending.single.period, '2026-06');
    });

    test('a property rule overrides the house default', () async {
      final propertyId = await db.addProperty('Kololo Court');
      final unitId = await db.addUnit(propertyId, 'B2', 500000);
      final tenantId = await db.addTenant('Grace Hopper');
      final leaseId = await db.startLease(
        unitId: unitId,
        tenantId: tenantId,
        rent: 500000,
      );
      await db.raiseRent(leaseId, '2026-06');

      await db.setLateFeeRule(graceDays: 5, fixedAmount: 20000);
      await db.setLateFeeRule(
        propertyId: propertyId,
        graceDays: 5,
        fixedAmount: 50000,
      );

      final pending = await db.pendingLateFees(asAt: DateTime(2026, 7, 10));
      final kololo = pending.where((f) => f.property == 'Kololo Court');
      expect(kololo.single.amount, 50000);
    });

    test('a property with no rule of its own inherits, it is not exempt',
        () async {
      await overdueLease();
      await db.setLateFeeRule(graceDays: 5, fixedAmount: 20000);

      final pending = await db.pendingLateFees(asAt: DateTime(2026, 7, 10));
      expect(pending.single.property, 'Bugolobi Flats');
      expect(pending.single.amount, 20000);
    });

    test('an inactive rule charges nothing', () async {
      await overdueLease();
      await db.setLateFeeRule(
        graceDays: 5,
        fixedAmount: 20000,
        active: false,
      );
      expect(await db.pendingLateFees(asAt: DateTime(2026, 7, 10)), isEmpty);
    });

    test('a late fee lands on arrears like any other charge', () async {
      // Raised as an ordinary rent_charge so it flows through arrears and the
      // rent desk with no special case anywhere.
      final leaseId = await overdueLease();
      await db.setLateFeeRule(graceDays: 5, fixedAmount: 20000);
      await db.applyLateFees(asAt: DateTime(2026, 7, 10), operator: 'agent');

      expect(await db.chargedOn(leaseId), 820000);
      expect(await db.arrearsOn(leaseId), 820000);
    });
  });

  group('rent roll', () {
    test('a vacant unit is on the roll, because what is empty matters',
        () async {
      final propertyId = await db.addProperty('Bugolobi Flats');
      final let = await db.addUnit(propertyId, 'A1', 800000);
      await db.addUnit(propertyId, 'A2', 750000);
      final tenantId = await db.addTenant('Ada Byron');
      final leaseId = await db.startLease(
        unitId: let,
        tenantId: tenantId,
        rent: 800000,
      );
      await db.raiseRent(leaseId, '2026-06');
      await db.takeRent(
        leaseId: leaseId,
        amount: 300000,
        method: 'cash',
        operator: 'agent',
      );

      final roll = await db.rentRoll();
      expect(roll, hasLength(2));

      final a1 = roll.firstWhere((r) => r['unit'] == 'A1');
      expect(a1['tenant'], 'Ada Byron');
      expect(a1['charged'], 800000);
      expect(a1['paid'], 300000);

      final a2 = roll.firstWhere((r) => r['unit'] == 'A2');
      expect(a2['tenant'], isNull);
      expect(a2['charged'], 0);
    });
  });

  group('owner statement', () {
    test('is cash basis: charged but unpaid rent is not collected', () async {
      // It is the money that actually exists to hand over. An agent who sent a
      // landlord a statement counting rent nobody paid would be asked for it.
      final propertyId = await db.addProperty('Bugolobi Flats');
      final unitId = await db.addUnit(propertyId, 'A1', 800000);
      final tenantId = await db.addTenant('Ada Byron');
      final leaseId = await db.startLease(
        unitId: unitId,
        tenantId: tenantId,
        rent: 800000,
      );
      await db.raiseRent(leaseId, '2026-06');
      await db.setPropertyOwner(
        propertyId: propertyId,
        ownerName: 'Mrs Nakato',
        managementFeePercent: 10,
      );

      final now = DateTime.now();
      final statement = await db.ownerStatement(
        propertyId: propertyId,
        from: DateTime(now.year, now.month),
        to: DateTime(now.year, now.month + 1)
            .subtract(const Duration(microseconds: 1)),
      );

      expect(statement.rentCollected, 0);
      expect(statement.managementFee, 0);
      expect(statement.netToOwner, 0);
      expect(statement.ownerName, 'Mrs Nakato');
    });

    test('deducts the fee and closed maintenance from what came in', () async {
      final propertyId = await db.addProperty('Bugolobi Flats');
      final unitId = await db.addUnit(propertyId, 'A1', 800000);
      final tenantId = await db.addTenant('Ada Byron');
      final leaseId = await db.startLease(
        unitId: unitId,
        tenantId: tenantId,
        rent: 800000,
      );
      await db.setPropertyOwner(
        propertyId: propertyId,
        ownerName: 'Mrs Nakato',
        managementFeePercent: 10,
      );
      await db.takeRent(
        leaseId: leaseId,
        amount: 800000,
        method: 'bank',
        operator: 'agent',
      );

      final done = await db.raiseTicket(unitId: unitId, summary: 'Tap');
      await db.setTicketStatus(done, 'done', cost: 50000);
      // An open job has an estimate, not a cost. Deducting a guess from a
      // landlord's money is worse than deducting it a month late.
      final open = await db.raiseTicket(unitId: unitId, summary: 'Roof');
      await db.setTicketStatus(open, 'in_progress', cost: 900000);

      final now = DateTime.now();
      final statement = await db.ownerStatement(
        propertyId: propertyId,
        from: DateTime(now.year, now.month),
        to: DateTime(now.year, now.month + 1)
            .subtract(const Duration(microseconds: 1)),
      );

      expect(statement.rentCollected, 800000);
      expect(statement.maintenance, 50000);
      expect(statement.managementFee, 80000);
      expect(statement.netToOwner, 670000);
    });

    test('a month with a big repair goes negative, and says so', () async {
      // The landlord owes the agent that month. Clamping it at zero would hide
      // a real debt, so the number is allowed to be negative.
      final propertyId = await db.addProperty('Bugolobi Flats');
      final unitId = await db.addUnit(propertyId, 'A1', 800000);
      final tenantId = await db.addTenant('Ada Byron');
      final leaseId = await db.startLease(
        unitId: unitId,
        tenantId: tenantId,
        rent: 800000,
      );
      await db.setPropertyOwner(
        propertyId: propertyId,
        ownerName: 'Mrs Nakato',
        managementFeePercent: 10,
      );
      await db.takeRent(
        leaseId: leaseId,
        amount: 200000,
        method: 'cash',
        operator: 'agent',
      );
      final ticket = await db.raiseTicket(unitId: unitId, summary: 'Boiler');
      await db.setTicketStatus(ticket, 'done', cost: 900000);

      final now = DateTime.now();
      final statement = await db.ownerStatement(
        propertyId: propertyId,
        from: DateTime(now.year, now.month),
        to: DateTime(now.year, now.month + 1)
            .subtract(const Duration(microseconds: 1)),
      );

      expect(statement.netToOwner, lessThan(0));
      expect(statement.netToOwner, 200000 - 900000 - 20000);
    });

    test('an impossible management fee is refused', () async {
      final propertyId = await db.addProperty('Bugolobi Flats');
      await expectLater(
        db.setPropertyOwner(
          propertyId: propertyId,
          ownerName: 'Mrs Nakato',
          managementFeePercent: 140,
        ),
        throwsArgumentError,
      );
    });
  });

  group('schema migration', () {
    test('a v1 agent keeps their arrears ledger and gains late fees', () async {
      // This is a managing agent's record of who owes what. Losing a row of it
      // silently would be unrecoverable, and the rent_charges step is a full
      // table rebuild - so this is the assertion that matters most here.
      final path = '${tmp.path}/legacy.db';
      final legacy = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, _) async {
            await PosCoreSchema.create(d, productSalt: 'property_manager');
            await d.execute(
              'CREATE TABLE properties('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL,'
              "address TEXT NOT NULL DEFAULT '',"
              'created_at TEXT NOT NULL)',
            );
            await d.execute(
              'CREATE TABLE units('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'property_id INTEGER NOT NULL REFERENCES properties(id),'
              'label TEXT NOT NULL,'
              'rent REAL NOT NULL DEFAULT 0)',
            );
            await d.execute(
              'CREATE TABLE tenants('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'name TEXT NOT NULL,'
              "phone TEXT NOT NULL DEFAULT '',"
              'created_at TEXT NOT NULL)',
            );
            await d.execute(
              'CREATE TABLE leases('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'unit_id INTEGER NOT NULL REFERENCES units(id),'
              'tenant_id INTEGER NOT NULL REFERENCES tenants(id),'
              'rent REAL NOT NULL,'
              'started_on TEXT NOT NULL,'
              'ended_on TEXT,'
              'active INTEGER NOT NULL DEFAULT 1)',
            );
            // The v1 shape: UNIQUE on (lease_id, period) with no kind column.
            await d.execute(
              'CREATE TABLE rent_charges('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'lease_id INTEGER NOT NULL REFERENCES leases(id),'
              'period TEXT NOT NULL,'
              'amount REAL NOT NULL,'
              'raised_at TEXT NOT NULL,'
              'UNIQUE(lease_id, period))',
            );
            await d.execute(
              'CREATE TABLE rent_payments('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'lease_id INTEGER NOT NULL REFERENCES leases(id),'
              'receipt_no TEXT NOT NULL,'
              'amount REAL NOT NULL,'
              "method TEXT NOT NULL CHECK(method IN ('cash','mobile','bank')),"
              'operator TEXT NOT NULL,'
              'at TEXT NOT NULL)',
            );
            await d.execute(
              'CREATE TABLE maintenance_tickets('
              'id INTEGER PRIMARY KEY AUTOINCREMENT,'
              'unit_id INTEGER NOT NULL REFERENCES units(id),'
              'summary TEXT NOT NULL,'
              "priority TEXT NOT NULL CHECK(priority IN ('low','normal','urgent')),"
              "status TEXT NOT NULL CHECK(status IN ('open','in_progress','done')),"
              'cost REAL NOT NULL DEFAULT 0,'
              'raised_at TEXT NOT NULL,'
              'closed_at TEXT)',
            );

            await d.insert('properties', {
              'name': 'Bugolobi Flats',
              'created_at': DateTime.now().toIso8601String(),
            });
            await d.insert('units', {
              'property_id': 1,
              'label': 'A1',
              'rent': 800000,
            });
            await d.insert('tenants', {
              'name': 'Ada Byron',
              'created_at': DateTime.now().toIso8601String(),
            });
            await d.insert('leases', {
              'unit_id': 1,
              'tenant_id': 1,
              'rent': 800000,
              'started_on': DateTime.now().toIso8601String(),
              'active': 1,
            });
            await d.insert('rent_charges', {
              'lease_id': 1,
              'period': '2026-06',
              'amount': 800000,
              'raised_at': DateTime.now().toIso8601String(),
            });
          },
        ),
      );
      await legacy.close();

      PropertyDatabase.debugDatabasePath = path;

      // The ledger survived the rebuild.
      expect(await db.chargedOn(1), 800000);
      expect(await db.arrearsOn(1), 800000);
      expect((await db.properties()).single['name'], 'Bugolobi Flats');

      // And the rebuilt constraint now allows a second charge in the same
      // period, which is the entire reason for the rebuild.
      await db.setLateFeeRule(graceDays: 5, fixedAmount: 20000);
      expect(
        await db.applyLateFees(
          asAt: DateTime(2026, 7, 10),
          operator: 'agent',
        ),
        1,
      );
      expect(await db.arrearsOn(1), 820000);
    });
  });

}

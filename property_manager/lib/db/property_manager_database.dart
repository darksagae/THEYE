import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// Property Management's database. Core tables come from [PosCoreSchema];
/// only what makes this about buildings is here.
class PropertyDatabase {
  PropertyDatabase._();
  static final PropertyDatabase instance = PropertyDatabase._();

  static const productSalt = 'property_manager';

  /// Bumped whenever a table changes. Every bump needs a step in [_upgrade]
  /// *and* the same DDL in [_create] — an agent who upgrades and one who
  /// installs fresh must end up with identical schemas.
  static const schemaVersion = 2;

  /// Charge kinds on `rent_charges`. Rent and a late fee are both money owed
  /// and both belong on the same running balance, but an owner statement has
  /// to tell them apart — a landlord reading "collected" wants to know how
  /// much of it was the rent.
  static const kindRent = 'rent';
  static const kindLateFee = 'late_fee';

  Database? _db;
  static String? debugDatabasePath;

  static void initialiseFactory() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  Future<Database> get db async {
    final existing = _db;
    if (existing != null) return existing;
    initialiseFactory();
    return _db = await databaseFactory.openDatabase(
      debugDatabasePath ?? await TheyeStorage.databaseFile('property.db'),
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onCreate: _create,
        onUpgrade: _upgrade,
        onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  }

  Future<void> _create(Database d, int version) async {
    await PosCoreSchema.create(d, productSalt: productSalt);

    await d.execute('''
      CREATE TABLE properties(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        address TEXT NOT NULL DEFAULT '',
        owner_name TEXT NOT NULL DEFAULT '',
        management_fee_percent REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL)
    ''');

    await d.execute('''
      CREATE TABLE units(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        property_id INTEGER NOT NULL REFERENCES properties(id) ON DELETE CASCADE,
        label TEXT NOT NULL,
        rent REAL NOT NULL DEFAULT 0,
        UNIQUE(property_id, label))
    ''');

    await d.execute('''
      CREATE TABLE tenants(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL)
    ''');

    // A lease is what ties a tenant to a unit for a period. Rent charged comes
    // from the lease, not the unit, so raising a unit's rent does not silently
    // rewrite what a sitting tenant already owes.
    await d.execute('''
      CREATE TABLE leases(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        unit_id INTEGER NOT NULL REFERENCES units(id),
        tenant_id INTEGER NOT NULL REFERENCES tenants(id),
        rent REAL NOT NULL,
        started_on TEXT NOT NULL,
        ended_on TEXT,
        active INTEGER NOT NULL DEFAULT 1)
    ''');

    await d.execute('''
      CREATE TABLE rent_charges(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        lease_id INTEGER NOT NULL REFERENCES leases(id) ON DELETE CASCADE,
        period TEXT NOT NULL,
        kind TEXT NOT NULL DEFAULT 'rent' CHECK(kind IN ('rent','late_fee')),
        amount REAL NOT NULL,
        raised_at TEXT NOT NULL,
        UNIQUE(lease_id, period, kind))
    ''');

    await d.execute('''
      CREATE TABLE rent_payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        lease_id INTEGER NOT NULL REFERENCES leases(id),
        receipt_no TEXT NOT NULL,
        amount REAL NOT NULL,
        method TEXT NOT NULL CHECK(method IN ('cash','mobile','bank')),
        operator TEXT NOT NULL,
        at TEXT NOT NULL)
    ''');

    await d.execute('''
      CREATE TABLE maintenance_tickets(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        unit_id INTEGER NOT NULL REFERENCES units(id) ON DELETE CASCADE,
        summary TEXT NOT NULL,
        priority TEXT NOT NULL CHECK(priority IN ('low','normal','urgent')),
        status TEXT NOT NULL CHECK(status IN ('open','in_progress','done')),
        cost REAL NOT NULL DEFAULT 0,
        raised_at TEXT NOT NULL,
        closed_at TEXT)
    ''');

    await _createLateFeeRules(d);

    await d.execute('CREATE INDEX idx_units_property ON units(property_id)');
    await d.execute('CREATE INDEX idx_leases_unit ON leases(unit_id)');
  }

  Future<String> nextReceiptNo() async {
    final d = await db;
    final t = DateTime.now();
    final stamp =
        '${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}';
    final rows = await d.rawQuery(
      'SELECT COUNT(*) AS n FROM rent_payments WHERE receipt_no LIKE ?',
      ['RNT-$stamp-%'],
    );
    final n = ((rows.first['n'] ?? 0) as int) + 1;
    return 'RNT-$stamp-${n.toString().padLeft(4, '0')}';
  }

  Future<List<Map<String, Object?>>> properties() async =>
      (await db).query('properties', orderBy: 'name');

  Future<int> addProperty(String name, {String address = ''}) async {
    if (name.trim().isEmpty) throw ArgumentError('Property needs a name');
    return (await db).insert('properties', {
      'name': name.trim(),
      'address': address.trim(),
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<int> addUnit(int propertyId, String label, double rent) async {
    if (label.trim().isEmpty) throw ArgumentError('Unit needs a label');
    if (rent < 0) throw ArgumentError('Rent cannot be negative');
    return (await db).insert('units', {
      'property_id': propertyId,
      'label': label.trim(),
      'rent': rent,
    });
  }

  Future<int> addTenant(String name, {String phone = ''}) async {
    if (name.trim().isEmpty) throw ArgumentError('Tenant needs a name');
    return (await db).insert('tenants', {
      'name': name.trim(),
      'phone': phone.trim(),
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// Starts a lease. Refuses if the unit already has a live one — two tenants
  /// on one unit is always a data-entry mistake, and it corrupts every arrears
  /// figure downstream.
  Future<int> startLease({
    required int unitId,
    required int tenantId,
    required double rent,
    DateTime? startedOn,
  }) async {
    final d = await db;
    final existing = await d.query(
      'leases',
      where: 'unit_id = ? AND active = 1',
      whereArgs: [unitId],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      throw ArgumentError('That unit already has an active lease');
    }
    if (rent <= 0) throw ArgumentError('Rent must be greater than zero');
    return d.insert('leases', {
      'unit_id': unitId,
      'tenant_id': tenantId,
      'rent': rent,
      'started_on': (startedOn ?? DateTime.now()).toIso8601String(),
      'active': 1,
    });
  }

  Future<void> endLease(int leaseId) async {
    await (await db).update(
      'leases',
      {'active': 0, 'ended_on': DateTime.now().toIso8601String()},
      where: 'id = ?',
      whereArgs: [leaseId],
    );
  }

  /// Raises the charge for a period, e.g. '2026-08'. Idempotent: running the
  /// month-end twice must not double what a tenant owes.
  Future<void> raiseRent(int leaseId, String period) async {
    final d = await db;
    final lease = await d.query(
      'leases',
      where: 'id = ?',
      whereArgs: [leaseId],
      limit: 1,
    );
    if (lease.isEmpty) throw ArgumentError('No such lease');
    await d.insert('rent_charges', {
      'lease_id': leaseId,
      'period': period,
      'amount': (lease.first['rent'] as num).toDouble(),
      'raised_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<double> chargedOn(int leaseId) async {
    final rows = await (await db).rawQuery(
      'SELECT COALESCE(SUM(amount),0) AS t FROM rent_charges WHERE lease_id = ?',
      [leaseId],
    );
    return ((rows.first['t'] ?? 0) as num).toDouble();
  }

  Future<double> paidOn(int leaseId) async {
    final rows = await (await db).rawQuery(
      'SELECT COALESCE(SUM(amount),0) AS t FROM rent_payments WHERE lease_id = ?',
      [leaseId],
    );
    return ((rows.first['t'] ?? 0) as num).toDouble();
  }

  Future<double> arrearsOn(int leaseId) async =>
      await chargedOn(leaseId) - await paidOn(leaseId);

  Future<String> takeRent({
    required int leaseId,
    required double amount,
    required String method,
    required String operator,
  }) async {
    if (amount <= 0) throw ArgumentError('Amount must be greater than zero');
    final d = await db;
    final receiptNo = await nextReceiptNo();

    await d.insert('rent_payments', {
      'lease_id': leaseId,
      'receipt_no': receiptNo,
      'amount': amount,
      'method': method,
      'operator': operator,
      'at': DateTime.now().toIso8601String(),
    });

    await Ledger.post(
      type: 'rent',
      ref: receiptNo,
      memo: 'Rent received',
      operator: operator,
      lines: [
        {'account': Ledger.channelAccount(method), 'debit': amount, 'credit': 0.0},
        {'account': Ledger.salesRevenue, 'debit': 0.0, 'credit': amount},
      ],
    );

    await PosCoreSchema.audit(
      d,
      operator: operator,
      action: 'rent-payment',
      details: '$receiptNo, lease $leaseId, $amount',
    );
    return receiptNo;
  }

  /// Live leases with what each owes. The rent desk's whole world.
  Future<List<Map<String, Object?>>> activeLeases({String? query}) async {
    final d = await db;
    return d.rawQuery(
      '''SELECT l.id AS lease_id, l.rent, t.name AS tenant, t.phone,
                u.label AS unit, p.name AS property
         FROM leases l
         JOIN tenants t ON t.id = l.tenant_id
         JOIN units u ON u.id = l.unit_id
         JOIN properties p ON p.id = u.property_id
         WHERE l.active = 1 AND (? = '' OR t.name LIKE ? OR u.label LIKE ?)
         ORDER BY p.name, u.label''',
      [query ?? '', '%${query ?? ''}%', '%${query ?? ''}%'],
    );
  }

  Future<int> raiseTicket({
    required int unitId,
    required String summary,
    String priority = 'normal',
  }) async {
    if (summary.trim().isEmpty) throw ArgumentError('Describe the problem');
    return (await db).insert('maintenance_tickets', {
      'unit_id': unitId,
      'summary': summary.trim(),
      'priority': priority,
      'status': 'open',
      'cost': 0,
      'raised_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Map<String, Object?>>> tickets({bool openOnly = true}) async {
    final d = await db;
    return d.rawQuery(
      '''SELECT m.*, u.label AS unit, p.name AS property
         FROM maintenance_tickets m
         JOIN units u ON u.id = m.unit_id
         JOIN properties p ON p.id = u.property_id
         ${openOnly ? "WHERE m.status != 'done'" : ''}
         ORDER BY CASE m.priority WHEN 'urgent' THEN 0 WHEN 'normal' THEN 1 ELSE 2 END,
                  m.raised_at DESC''',
    );
  }

  Future<void> setTicketStatus(int id, String status, {double? cost}) async {
    await (await db).update(
      'maintenance_tickets',
      {
        'status': status,
        if (cost != null) 'cost': cost,
        if (status == 'done') 'closed_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// v1 -> v2: late fees, and the owner-facing fields on a property.
  ///
  /// The `rent_charges` step is a table rebuild, which is the honest fix
  /// rather than a clever one: v1 declared `UNIQUE(lease_id, period)` as a
  /// table constraint, and SQLite cannot drop a table constraint in place. A
  /// late fee is a second charge in the same period, so that constraint has to
  /// become `UNIQUE(lease_id, period, kind)` or the fee can never be raised.
  ///
  /// Every existing charge is copied across as ordinary rent. This is a
  /// managing agent's arrears ledger; losing a row of it silently would be
  /// unrecoverable.
  Future<void> _upgrade(Database d, int from, int to) async {
    if (from < 2) {
      await d.execute(
        "ALTER TABLE properties ADD COLUMN owner_name TEXT NOT NULL DEFAULT ''",
      );
      await d.execute(
        'ALTER TABLE properties '
        'ADD COLUMN management_fee_percent REAL NOT NULL DEFAULT 0',
      );

      await d.execute('''
        CREATE TABLE rent_charges_v2(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          lease_id INTEGER NOT NULL REFERENCES leases(id) ON DELETE CASCADE,
          period TEXT NOT NULL,
          kind TEXT NOT NULL DEFAULT 'rent' CHECK(kind IN ('rent','late_fee')),
          amount REAL NOT NULL,
          raised_at TEXT NOT NULL,
          UNIQUE(lease_id, period, kind))
      ''');
      await d.execute(
        'INSERT INTO rent_charges_v2(id, lease_id, period, kind, amount, '
        'raised_at) SELECT id, lease_id, period, ?, amount, raised_at '
        'FROM rent_charges',
        [kindRent],
      );
      await d.execute('DROP TABLE rent_charges');
      await d.execute('ALTER TABLE rent_charges_v2 RENAME TO rent_charges');

      await _createLateFeeRules(d);
    }
  }

  /// One rule per property, plus an optional house default.
  ///
  /// `property_id` is nullable and that null is the point: an agent with
  /// thirty buildings sets the terms once, and overrides only the building
  /// whose landlord insists on something different.
  static Future<void> _createLateFeeRules(Database d) async {
    await d.execute('''
      CREATE TABLE late_fee_rules(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        property_id INTEGER REFERENCES properties(id) ON DELETE CASCADE,
        grace_days INTEGER NOT NULL DEFAULT 5,
        fixed_amount REAL NOT NULL DEFAULT 0,
        percent REAL NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1)
    ''');
    await d.execute(
      'CREATE UNIQUE INDEX idx_late_fee_rule_property '
      'ON late_fee_rules(COALESCE(property_id, -1))',
    );
  }

  // ------------------------------------------------------------- late fees

  Future<List<Map<String, Object?>>> lateFeeRules() async =>
      (await db).rawQuery(
        '''SELECT r.*, p.name AS property_name
           FROM late_fee_rules r
           LEFT JOIN properties p ON p.id = r.property_id
           ORDER BY p.name''',
      );

  /// Sets the rule for one property, or the house default when [propertyId]
  /// is null. Upserts, so an agent changing the terms edits rather than
  /// accumulates.
  Future<void> setLateFeeRule({
    int? propertyId,
    int graceDays = 5,
    double fixedAmount = 0,
    double percent = 0,
    bool active = true,
  }) async {
    if (graceDays < 0) throw ArgumentError('Grace days cannot be negative');
    if (fixedAmount < 0 || percent < 0) {
      throw ArgumentError('A late fee cannot be negative');
    }
    if (percent > 100) throw ArgumentError('A percentage over 100 is a typo');
    final d = await db;
    final existing = await d.query(
      'late_fee_rules',
      where: propertyId == null ? 'property_id IS NULL' : 'property_id = ?',
      whereArgs: propertyId == null ? null : [propertyId],
      limit: 1,
    );
    final row = {
      'property_id': propertyId,
      'grace_days': graceDays,
      'fixed_amount': fixedAmount,
      'percent': percent,
      'active': active ? 1 : 0,
    };
    if (existing.isEmpty) {
      await d.insert('late_fee_rules', row);
    } else {
      await d.update(
        'late_fee_rules',
        row,
        where: 'id = ?',
        whereArgs: [existing.first['id']],
      );
    }
  }

  /// What applying late fees *would* charge, and why.
  ///
  /// Separate from [applyLateFees] on purpose. A charge the software invented
  /// and applied on its own is the fastest way to lose a tenant's trust and an
  /// agent's, so the agent sees the list first and presses the button.
  ///
  /// A period is late when its charge is unpaid and the grace days after the
  /// end of that period have passed. Payments are matched against the tenant's
  /// oldest debt rather than to a specific charge, which is how a running
  /// arrears balance actually behaves.
  Future<List<PendingLateFee>> pendingLateFees({DateTime? asAt}) async {
    final now = asAt ?? DateTime.now();
    final d = await db;

    final rows = await d.rawQuery('''
      SELECT c.lease_id, c.period, c.amount, l.rent,
             p.id AS property_id, p.name AS property, u.label AS unit,
             t.name AS tenant
      FROM rent_charges c
      JOIN leases l ON l.id = c.lease_id
      JOIN units u ON u.id = l.unit_id
      JOIN properties p ON p.id = u.property_id
      JOIN tenants t ON t.id = l.tenant_id
      WHERE c.kind = ?
      ORDER BY c.lease_id, c.period
    ''', [kindRent]);

    // One rule lookup per property, and the house default once.
    final rules = await lateFeeRules();
    Map<String, Object?>? ruleFor(int propertyId) {
      for (final r in rules) {
        if (r['property_id'] == propertyId) return r;
      }
      for (final r in rules) {
        if (r['property_id'] == null) return r;
      }
      return null;
    }

    final alreadyCharged = <String>{
      for (final r in await d.query(
        'rent_charges',
        columns: ['lease_id', 'period'],
        where: 'kind = ?',
        whereArgs: [kindLateFee],
      ))
        '${r['lease_id']}|${r['period']}',
    };

    // Paid-to-date per lease, spent oldest first.
    final paid = <int, double>{};
    for (final row in rows) {
      paid.putIfAbsent(row['lease_id'] as int, () => 0);
    }
    for (final leaseId in paid.keys.toList()) {
      paid[leaseId] = await paidOn(leaseId);
    }

    final out = <PendingLateFee>[];
    for (final row in rows) {
      final leaseId = row['lease_id'] as int;
      final amount = (row['amount'] as num).toDouble();
      final covered = (paid[leaseId] ?? 0) >= amount;
      paid[leaseId] = (paid[leaseId] ?? 0) - amount;
      if (covered) continue;

      final rule = ruleFor(row['property_id'] as int);
      if (rule == null || rule['active'] == 0) continue;

      final period = row['period'] as String;
      if (alreadyCharged.contains('$leaseId|$period')) continue;

      final due = periodEnd(period);
      if (due == null) continue;
      final graceDays = rule['grace_days'] as int;
      if (!now.isAfter(due.add(Duration(days: graceDays)))) continue;

      final fee =
          (rule['fixed_amount'] as num).toDouble() +
          amount * (rule['percent'] as num).toDouble() / 100;
      if (fee <= 0) continue;

      out.add(
        PendingLateFee(
          leaseId: leaseId,
          period: period,
          amount: (fee * 100).roundToDouble() / 100,
          tenant: row['tenant'] as String,
          property: row['property'] as String,
          unit: row['unit'] as String,
          daysLate: now.difference(due).inDays,
        ),
      );
    }
    return out;
  }

  /// Raises the fees [pendingLateFees] listed. Returns how many were added.
  ///
  /// Idempotent through `UNIQUE(lease_id, period, kind)`: running month-end
  /// twice cannot double what a tenant owes, which is the same guarantee
  /// [raiseRent] already gives.
  Future<int> applyLateFees({
    DateTime? asAt,
    required String operator,
  }) async {
    final pending = await pendingLateFees(asAt: asAt);
    if (pending.isEmpty) return 0;
    final d = await db;

    for (final fee in pending) {
      await d.insert('rent_charges', {
        'lease_id': fee.leaseId,
        'period': fee.period,
        'kind': kindLateFee,
        'amount': fee.amount,
        'raised_at': (asAt ?? DateTime.now()).toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }

    await PosCoreSchema.audit(
      d,
      operator: operator,
      action: 'late-fees-applied',
      details: '${pending.length} charges',
    );
    return pending.length;
  }

  /// Last day of a '2026-08' period. Null for anything that is not one.
  ///
  /// Periods are free text in the schema and always have been, so this has to
  /// cope with an agent who typed "August" — by declining to guess rather than
  /// by inventing a due date and charging against it.
  static DateTime? periodEnd(String period) {
    final match = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(period.trim());
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    if (month < 1 || month > 12) return null;
    // Day zero of the next month is the last day of this one.
    return DateTime(year, month + 1, 0);
  }

  // --------------------------------------------------------------- reports

  /// Every unit, its tenant, its rent and what it owes, as at today.
  ///
  /// The document a managing agent lives in. Vacant units are included with no
  /// tenant, because "what is empty" is half the reason to look at it.
  Future<List<Map<String, Object?>>> rentRoll() async => (await db).rawQuery(
    '''SELECT p.name AS property, u.label AS unit, u.rent AS listed_rent,
              t.name AS tenant, l.id AS lease_id, l.rent AS lease_rent,
              COALESCE((SELECT SUM(amount) FROM rent_charges c
                        WHERE c.lease_id = l.id), 0) AS charged,
              COALESCE((SELECT SUM(amount) FROM rent_payments r
                        WHERE r.lease_id = l.id), 0) AS paid
       FROM units u
       JOIN properties p ON p.id = u.property_id
       LEFT JOIN leases l ON l.unit_id = u.id AND l.active = 1
       LEFT JOIN tenants t ON t.id = l.tenant_id
       ORDER BY p.name, u.label''',
  );

  /// What the agent hands the landlord each month.
  ///
  /// Rent collected in the period, maintenance spent on that property in the
  /// period, the management fee on what was collected, and the net owed to the
  /// owner. Cash basis — collected, not charged — because that is the money
  /// that actually exists to hand over.
  Future<OwnerStatement> ownerStatement({
    required int propertyId,
    required DateTime from,
    required DateTime to,
  }) async {
    final d = await db;
    final property = await d.query(
      'properties',
      where: 'id = ?',
      whereArgs: [propertyId],
      limit: 1,
    );
    if (property.isEmpty) throw ArgumentError('No such property');

    final fromIso = from.toIso8601String();
    final toIso = to.toIso8601String();

    final collected = await d.rawQuery(
      '''SELECT COALESCE(SUM(r.amount), 0) AS t
         FROM rent_payments r
         JOIN leases l ON l.id = r.lease_id
         JOIN units u ON u.id = l.unit_id
         WHERE u.property_id = ? AND r.at >= ? AND r.at <= ?''',
      [propertyId, fromIso, toIso],
    );

    // Closed tickets only. An open job has an estimate, not a cost, and an
    // owner statement is not the place to deduct a guess.
    final expenses = await d.rawQuery(
      '''SELECT COALESCE(SUM(m.cost), 0) AS t
         FROM maintenance_tickets m
         JOIN units u ON u.id = m.unit_id
         WHERE u.property_id = ? AND m.status = 'done'
           AND m.closed_at >= ? AND m.closed_at <= ?''',
      [propertyId, fromIso, toIso],
    );

    final lines = await d.rawQuery(
      '''SELECT u.label AS unit, t.name AS tenant,
                COALESCE(SUM(r.amount), 0) AS collected
         FROM units u
         LEFT JOIN leases l ON l.unit_id = u.id
         LEFT JOIN tenants t ON t.id = l.tenant_id
         LEFT JOIN rent_payments r
           ON r.lease_id = l.id AND r.at >= ? AND r.at <= ?
         WHERE u.property_id = ?
         GROUP BY u.id
         ORDER BY u.label''',
      [fromIso, toIso, propertyId],
    );

    final rentCollected = ((collected.first['t'] ?? 0) as num).toDouble();
    final maintenance = ((expenses.first['t'] ?? 0) as num).toDouble();
    final feePercent =
        (property.first['management_fee_percent'] as num).toDouble();

    return OwnerStatement(
      propertyName: property.first['name'] as String,
      ownerName: (property.first['owner_name'] ?? '') as String,
      from: from,
      to: to,
      rentCollected: rentCollected,
      maintenance: maintenance,
      managementFeePercent: feePercent,
      lines: [
        for (final row in lines)
          (
            unit: row['unit'] as String,
            tenant: (row['tenant'] ?? '') as String,
            collected: ((row['collected'] ?? 0) as num).toDouble(),
          ),
      ],
    );
  }

  Future<void> setPropertyOwner({
    required int propertyId,
    required String ownerName,
    required double managementFeePercent,
  }) async {
    if (managementFeePercent < 0 || managementFeePercent > 100) {
      throw ArgumentError('A management fee outside 0-100% is a typo');
    }
    await (await db).update(
      'properties',
      {
        'owner_name': ownerName.trim(),
        'management_fee_percent': managementFeePercent,
      },
      where: 'id = ?',
      whereArgs: [propertyId],
    );
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

/// A late fee that would be raised, with enough context for an agent to
/// recognise it on the preview list.
class PendingLateFee {
  const PendingLateFee({
    required this.leaseId,
    required this.period,
    required this.amount,
    required this.tenant,
    required this.property,
    required this.unit,
    required this.daysLate,
  });

  final int leaseId;
  final String period;
  final double amount;
  final String tenant;
  final String property;
  final String unit;
  final int daysLate;
}

typedef OwnerStatementLine = ({String unit, String tenant, double collected});

/// One month of one building, from the owner's point of view.
class OwnerStatement {
  const OwnerStatement({
    required this.propertyName,
    required this.ownerName,
    required this.from,
    required this.to,
    required this.rentCollected,
    required this.maintenance,
    required this.managementFeePercent,
    required this.lines,
  });

  final String propertyName;
  final String ownerName;
  final DateTime from;
  final DateTime to;

  /// Cash basis: what came in, not what was charged. It is the money that
  /// actually exists to hand over.
  final double rentCollected;

  final double maintenance;
  final double managementFeePercent;
  final List<OwnerStatementLine> lines;

  double get managementFee =>
      (rentCollected * managementFeePercent / 100 * 100).roundToDouble() / 100;

  /// What the owner is owed. Can be negative in a month where a boiler failed,
  /// and showing that plainly is the point of the document.
  double get netToOwner => rentCollected - maintenance - managementFee;
}

import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// Property Management's database. Core tables come from [PosCoreSchema];
/// only what makes this about buildings is here.
class PropertyDatabase {
  PropertyDatabase._();
  static final PropertyDatabase instance = PropertyDatabase._();

  static const productSalt = 'property_manager';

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
        version: 1,
        onCreate: _create,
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
        amount REAL NOT NULL,
        raised_at TEXT NOT NULL,
        UNIQUE(lease_id, period))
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

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

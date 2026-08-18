import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// Membership Management's database. Core tables come from [PosCoreSchema].
class MembershipDatabase {
  MembershipDatabase._();
  static final MembershipDatabase instance = MembershipDatabase._();

  static const productSalt = 'membership_manager';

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
      debugDatabasePath ?? await TheyeStorage.databaseFile('membership.db'),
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
      CREATE TABLE plans(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        price REAL NOT NULL,
        days INTEGER NOT NULL,
        active INTEGER NOT NULL DEFAULT 1)
    ''');

    await d.execute('''
      CREATE TABLE members(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        member_no TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        phone TEXT NOT NULL DEFAULT '',
        joined_at TEXT NOT NULL,
        active INTEGER NOT NULL DEFAULT 1)
    ''');

    // A subscription is a dated window, not a flag. "Is this person a member?"
    // is then a question about today's date rather than about whether somebody
    // remembered to flip a boolean when the money ran out.
    await d.execute('''
      CREATE TABLE subscriptions(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
        plan_id INTEGER NOT NULL REFERENCES plans(id),
        starts_on TEXT NOT NULL,
        ends_on TEXT NOT NULL,
        price REAL NOT NULL,
        created_at TEXT NOT NULL)
    ''');

    await d.execute('''
      CREATE TABLE payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        member_id INTEGER NOT NULL REFERENCES members(id),
        subscription_id INTEGER REFERENCES subscriptions(id),
        receipt_no TEXT NOT NULL,
        amount REAL NOT NULL,
        method TEXT NOT NULL CHECK(method IN ('cash','mobile','bank')),
        operator TEXT NOT NULL,
        at TEXT NOT NULL)
    ''');

    await d.execute('''
      CREATE TABLE check_ins(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
        at TEXT NOT NULL,
        allowed INTEGER NOT NULL)
    ''');

    await d.execute(
      'CREATE INDEX idx_subs_member ON subscriptions(member_id, ends_on)',
    );
    await d.execute('CREATE INDEX idx_checkins_member ON check_ins(member_id)');
  }

  Future<String> nextReceiptNo() async {
    final d = await db;
    final t = DateTime.now();
    final stamp =
        '${t.year}${t.month.toString().padLeft(2, '0')}${t.day.toString().padLeft(2, '0')}';
    final rows = await d.rawQuery(
      'SELECT COUNT(*) AS n FROM payments WHERE receipt_no LIKE ?',
      ['MEM-$stamp-%'],
    );
    final n = ((rows.first['n'] ?? 0) as int) + 1;
    return 'MEM-$stamp-${n.toString().padLeft(4, '0')}';
  }

  static String _day(DateTime d) =>
      DateTime(d.year, d.month, d.day).toIso8601String();

  Future<int> addPlan(String name, double price, int days) async {
    if (name.trim().isEmpty) throw ArgumentError('Plan needs a name');
    if (price < 0) throw ArgumentError('Price cannot be negative');
    if (days <= 0) throw ArgumentError('A plan must last at least a day');
    return (await db).insert('plans', {
      'name': name.trim(),
      'price': price,
      'days': days,
      'active': 1,
    });
  }

  Future<List<Map<String, Object?>>> plans() async =>
      (await db).query('plans', where: 'active = 1', orderBy: 'price');

  Future<int> addMember({
    required String memberNo,
    required String name,
    String phone = '',
  }) async {
    if (memberNo.trim().isEmpty) throw ArgumentError('Member needs a number');
    if (name.trim().isEmpty) throw ArgumentError('Member needs a name');
    return (await db).insert('members', {
      'member_no': memberNo.trim(),
      'name': name.trim(),
      'phone': phone.trim(),
      'joined_at': DateTime.now().toIso8601String(),
      'active': 1,
    });
  }

  Future<List<Map<String, Object?>>> members({String? query}) async {
    final d = await db;
    return d.rawQuery(
      '''SELECT m.*,
                (SELECT MAX(s.ends_on) FROM subscriptions s WHERE s.member_id = m.id)
                  AS expires_on
         FROM members m
         WHERE m.active = 1 AND (? = '' OR m.name LIKE ? OR m.member_no LIKE ?)
         ORDER BY m.name''',
      [query ?? '', '%${query ?? ''}%', '%${query ?? ''}%'],
    );
  }

  /// When this member's access currently runs out, or null if never subscribed.
  Future<DateTime?> expiryFor(int memberId) async {
    final rows = await (await db).rawQuery(
      'SELECT MAX(ends_on) AS e FROM subscriptions WHERE member_id = ?',
      [memberId],
    );
    final raw = rows.first['e'] as String?;
    return raw == null ? null : DateTime.tryParse(raw);
  }

  Future<bool> isCurrent(int memberId, {DateTime? on}) async {
    final expiry = await expiryFor(memberId);
    if (expiry == null) return false;
    final when = on ?? DateTime.now();
    return !expiry.isBefore(DateTime(when.year, when.month, when.day));
  }

  /// Sells a plan and takes the money in one step.
  ///
  /// Renewals extend from the current expiry rather than from today, so
  /// somebody who renews a week early does not lose that week. If the
  /// membership already lapsed, the new period starts today — backdating it
  /// would sell them time they cannot use.
  Future<({int subscriptionId, String receiptNo, DateTime endsOn})> sellPlan({
    required int memberId,
    required int planId,
    required String method,
    required String operator,
    DateTime? on,
  }) async {
    final d = await db;
    final planRows = await d.query(
      'plans',
      where: 'id = ?',
      whereArgs: [planId],
      limit: 1,
    );
    if (planRows.isEmpty) throw ArgumentError('No such plan');

    final plan = planRows.first;
    final price = (plan['price'] as num).toDouble();
    final days = plan['days'] as int;

    final today = on ?? DateTime.now();
    final currentExpiry = await expiryFor(memberId);
    final startsOn =
        (currentExpiry != null && currentExpiry.isAfter(today))
        ? currentExpiry
        : today;
    final endsOn = startsOn.add(Duration(days: days));

    final subscriptionId = await d.insert('subscriptions', {
      'member_id': memberId,
      'plan_id': planId,
      'starts_on': _day(startsOn),
      'ends_on': _day(endsOn),
      'price': price,
      'created_at': DateTime.now().toIso8601String(),
    });

    final receiptNo = await nextReceiptNo();
    await d.insert('payments', {
      'member_id': memberId,
      'subscription_id': subscriptionId,
      'receipt_no': receiptNo,
      'amount': price,
      'method': method,
      'operator': operator,
      'at': DateTime.now().toIso8601String(),
    });

    await Ledger.post(
      type: 'membership',
      ref: receiptNo,
      memo: 'Membership: ${plan['name']}',
      operator: operator,
      lines: [
        {'account': Ledger.channelAccount(method), 'debit': price, 'credit': 0.0},
        {'account': Ledger.salesRevenue, 'debit': 0.0, 'credit': price},
      ],
    );

    await PosCoreSchema.audit(
      d,
      operator: operator,
      action: 'membership-sold',
      details: '$receiptNo, member $memberId, ${plan['name']}',
    );

    return (
      subscriptionId: subscriptionId,
      receiptNo: receiptNo,
      endsOn: endsOn,
    );
  }

  /// Records an attempt to come in. Refusals are recorded too — a member who
  /// keeps being turned away is exactly who the front desk needs to see.
  Future<bool> checkIn(int memberId, {DateTime? at}) async {
    final when = at ?? DateTime.now();
    final allowed = await isCurrent(memberId, on: when);
    await (await db).insert('check_ins', {
      'member_id': memberId,
      'at': when.toIso8601String(),
      'allowed': allowed ? 1 : 0,
    });
    return allowed;
  }

  Future<List<Map<String, Object?>>> recentCheckIns({int limit = 50}) async {
    final d = await db;
    return d.rawQuery(
      '''SELECT c.*, m.name, m.member_no FROM check_ins c
         JOIN members m ON m.id = c.member_id
         ORDER BY c.at DESC LIMIT ?''',
      [limit],
    );
  }

  /// Members lapsing within [days]. What the renewal chase list is built from.
  Future<List<Map<String, Object?>>> expiringSoon({int days = 7}) async {
    final now = DateTime.now();
    final cutoff = DateTime(
      now.year,
      now.month,
      now.day,
    ).add(Duration(days: days));
    final d = await db;
    return d.rawQuery(
      '''SELECT m.id, m.name, m.member_no, m.phone,
                MAX(s.ends_on) AS expires_on
         FROM members m
         JOIN subscriptions s ON s.member_id = m.id
         WHERE m.active = 1
         GROUP BY m.id
         HAVING MAX(s.ends_on) <= ?
         ORDER BY expires_on''',
      [_day(cutoff)],
    );
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// Membership Management's database. Core tables come from [PosCoreSchema].
class MembershipDatabase {
  MembershipDatabase._();
  static final MembershipDatabase instance = MembershipDatabase._();

  static const productSalt = 'membership_manager';

  /// Bumped whenever a table changes. Every bump needs a step in [_upgrade]
  /// *and* the same DDL in [_create] — a club that upgrades and one installed
  /// fresh must end up with identical schemas.
  static const schemaVersion = 3;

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
        photo_path TEXT,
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

    await _createHolds(d);

    await d.execute(
      'CREATE INDEX idx_subs_member ON subscriptions(member_id, ends_on)',
    );
    await d.execute('CREATE INDEX idx_checkins_member ON check_ins(member_id)');
  }

  /// v1 -> v2: freezing a membership.
  ///
  /// A ladder of `if`s so a club two versions behind walks every step. Never a
  /// drop-and-recreate: by the time this runs there are subscriptions people
  /// have paid for.
  Future<void> _upgrade(Database d, int from, int to) async {
    if (from < 2) await _createHolds(d);
    if (from < 3) await _addPhotographs(d);
  }

  /// v2 -> v3: an optional photograph of the member.
  ///
  /// Nullable and never required. A club that photographs nobody must work
  /// exactly as it does now, and a member without one shows their initials
  /// rather than a bundled silhouette -- a column of identical grey figures
  /// is no help at all to the person on the desk.
  static Future<void> _addPhotographs(Database d) async {
    await d.execute('ALTER TABLE members ADD COLUMN photo_path TEXT');
  }

  /// A hold is its own row rather than a flag on the subscription, because a
  /// member can pause more than once in a year and the gym needs to be able to
  /// say when and why. `lifted_on` distinguishes a hold that ran its course
  /// from one somebody came back early from.
  static Future<void> _createHolds(Database d) async {
    await d.execute('''
      CREATE TABLE member_holds(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
        subscription_id INTEGER REFERENCES subscriptions(id) ON DELETE SET NULL,
        started_on TEXT NOT NULL,
        ends_on TEXT NOT NULL,
        reason TEXT NOT NULL DEFAULT '',
        lifted_on TEXT,
        created_at TEXT NOT NULL)
    ''');
    await d.execute(
      'CREATE INDEX idx_holds_member ON member_holds(member_id, lifted_on)',
    );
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

  /// Puts a photograph on a member, or takes it off with null.
  ///
  /// The path is stored, never the bytes: `PhotoStore` has already copied the
  /// file into the club's own folder, so the row points at somewhere that
  /// survives the original being tidied out of Downloads.
  Future<void> setMemberPhoto(int memberId, String? path) async =>
      (await db).update(
        'members',
        {'photo_path': path},
        where: 'id = ?',
        whereArgs: [memberId],
      );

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
  ///
  /// Returns whether they were let in **and why not**, because "not allowed"
  /// on its own leaves the desk unable to answer the next question. A member
  /// on hold is a different conversation from one who has lapsed: the first
  /// needs their hold lifting, the second needs to buy a plan.
  Future<DoorDecision> checkIn(int memberId, {DateTime? at}) async {
    final when = at ?? DateTime.now();

    final hold = await activeHold(memberId, on: when);
    final current = await isCurrent(memberId, on: when);

    final decision = hold != null
        ? DoorDecision.onHold(DateTime.parse(hold['ends_on'] as String))
        : (current ? DoorDecision.allowed() : DoorDecision.lapsed());

    await (await db).insert('check_ins', {
      'member_id': memberId,
      'at': when.toIso8601String(),
      'allowed': decision.allowed ? 1 : 0,
    });
    return decision;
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
  /// The chase list: who lapses within `days`, or who has already lapsed when
  /// `days` is 0.
  ///
  /// The window has a floor as well as a ceiling. Without one every call
  /// returned the whole history of lapses as well — the screen's three tabs
  /// were nested supersets rather than a partition, and "Next 7 days" listed
  /// members who had gone six months earlier. A chase list is only useful if
  /// it is the people to ring today.
  Future<List<Map<String, Object?>>> expiringSoon({int days = 7}) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final cutoff = today.add(Duration(days: days));
    final d = await db;
    // days == 0 is the backward-looking tab, so it keeps everything up to
    // today and takes no floor.
    final floor = days > 0 ? 'AND MAX(s.ends_on) >= ?' : '';
    return d.rawQuery(
      // A member on hold is left off the chase list. They told the gym they
      // were going; ringing them about a renewal is how a pause turns into a
      // cancellation.
      '''SELECT m.id, m.name, m.member_no, m.phone,
                MAX(s.ends_on) AS expires_on
         FROM members m
         JOIN subscriptions s ON s.member_id = m.id
         WHERE m.active = 1
           AND NOT EXISTS (
             SELECT 1 FROM member_holds h
             WHERE h.member_id = m.id AND h.lifted_on IS NULL
               AND h.started_on <= ? AND h.ends_on >= ?)
         GROUP BY m.id
         HAVING MAX(s.ends_on) <= ? $floor
         ORDER BY expires_on''',
      [
        _day(now),
        _day(now),
        _day(cutoff),
        if (days > 0) _day(today),
      ],
    );
  }

  // ------------------------------------------------------------------ holds

  /// Puts a membership on hold. Travel, injury, a lean month.
  ///
  /// The most-requested membership operation and the one this product could
  /// not express at all: `subscriptions` has a start and an end and no notion
  /// of suspension, so the front desk's only move was to cancel and re-sell,
  /// which loses the member's history and usually the member.
  ///
  /// [endsOn] is the intended return date. It is intended rather than binding
  /// — [liftHold] settles up on the days actually held, because a member who
  /// comes back early should not be handed back time they did not lose.
  Future<int> holdMembership({
    required int memberId,
    required DateTime startedOn,
    required DateTime endsOn,
    String reason = '',
  }) async {
    if (!endsOn.isAfter(startedOn)) {
      throw ArgumentError('A hold has to end after it starts');
    }
    final d = await db;

    final member = await d.query(
      'members',
      where: 'id = ?',
      whereArgs: [memberId],
      limit: 1,
    );
    if (member.isEmpty) throw ArgumentError('No such member');

    // Overlapping holds would each extend the expiry for days the member only
    // lost once, which quietly hands out free membership.
    final clash = await d.rawQuery(
      '''SELECT id FROM member_holds
         WHERE member_id = ? AND lifted_on IS NULL
           AND started_on <= ? AND ends_on >= ?
         LIMIT 1''',
      [memberId, _day(endsOn), _day(startedOn)],
    );
    if (clash.isNotEmpty) {
      throw ArgumentError('This member already has a hold over those dates');
    }

    final subscription = await d.rawQuery(
      'SELECT id FROM subscriptions WHERE member_id = ? '
      'ORDER BY ends_on DESC LIMIT 1',
      [memberId],
    );

    return d.insert('member_holds', {
      'member_id': memberId,
      'subscription_id': subscription.isEmpty
          ? null
          : subscription.first['id'],
      'started_on': _day(startedOn),
      'ends_on': _day(endsOn),
      'reason': reason.trim(),
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  /// Ends a hold and gives back exactly the days it cost.
  ///
  /// The expiry moves out by [daysHeld], never by the length of the hold as
  /// originally booked. A member who paused for a month and came back after a
  /// week gets a week, and the gym does not give away three.
  Future<int> liftHold({
    required int holdId,
    DateTime? on,
    required String operator,
  }) async {
    final d = await db;
    final rows = await d.query(
      'member_holds',
      where: 'id = ?',
      whereArgs: [holdId],
      limit: 1,
    );
    if (rows.isEmpty) throw ArgumentError('No such hold');
    final hold = rows.first;
    if (hold['lifted_on'] != null) {
      throw ArgumentError('That hold has already been lifted');
    }

    final startedOn = DateTime.parse(hold['started_on'] as String);
    final liftedOn = on ?? DateTime.now();
    final days = daysHeld(startedOn, liftedOn);

    await d.update(
      'member_holds',
      {'lifted_on': _day(liftedOn)},
      where: 'id = ?',
      whereArgs: [holdId],
    );

    if (days > 0 && hold['subscription_id'] != null) {
      final subscription = await d.query(
        'subscriptions',
        where: 'id = ?',
        whereArgs: [hold['subscription_id']],
        limit: 1,
      );
      if (subscription.isNotEmpty) {
        final endsOn = DateTime.parse(subscription.first['ends_on'] as String);
        await d.update(
          'subscriptions',
          {'ends_on': _day(endsOn.add(Duration(days: days)))},
          where: 'id = ?',
          whereArgs: [hold['subscription_id']],
        );
      }
    }

    await PosCoreSchema.audit(
      d,
      operator: operator,
      action: 'hold-lifted',
      details: 'hold $holdId, member ${hold['member_id']}, $days days',
    );
    return days;
  }

  /// Whole days between the two dates, floored at zero.
  ///
  /// A pure function on purpose: this is the arithmetic the whole feature
  /// turns on, and getting it wrong either sells a member days they did not
  /// buy or quietly takes days they paid for. Both are the sort of thing a
  /// member notices and the gym does not.
  static int daysHeld(DateTime startedOn, DateTime liftedOn) {
    final from = DateTime(startedOn.year, startedOn.month, startedOn.day);
    final to = DateTime(liftedOn.year, liftedOn.month, liftedOn.day);
    final days = to.difference(from).inDays;
    return days < 0 ? 0 : days;
  }

  /// The live hold for a member, if there is one. Null otherwise.
  Future<Map<String, Object?>?> activeHold(int memberId, {DateTime? on}) async {
    final when = _day(on ?? DateTime.now());
    final rows = await (await db).rawQuery(
      '''SELECT * FROM member_holds
         WHERE member_id = ? AND lifted_on IS NULL
           AND started_on <= ? AND ends_on >= ?
         ORDER BY started_on LIMIT 1''',
      [memberId, when, when],
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, Object?>>> holds({bool activeOnly = true}) async {
    final when = _day(DateTime.now());
    return (await db).rawQuery(
      '''SELECT h.*, m.name, m.member_no, m.phone
         FROM member_holds h
         JOIN members m ON m.id = h.member_id
         ${activeOnly ? 'WHERE h.lifted_on IS NULL AND h.ends_on >= ?' : ''}
         ORDER BY h.started_on DESC''',
      activeOnly ? [when] : null,
    );
  }

  // --------------------------------------------------------------- at risk

  /// Members who have stopped coming, judged against their own habit.
  ///
  /// `check_ins` has been written since the first schema and nothing has ever
  /// read one back. This is that read, and the second half of the test is what
  /// makes it worth reading: somebody who has always come twice a month is not
  /// at risk for having missed a fortnight, and a list that says they are gets
  /// ignored within a week.
  ///
  /// So a member is at risk when they have been quiet for longer than
  /// [quietDays] **and** their recent rate has fallen against their own
  /// earlier rate. Members on hold are excluded — they told the gym they were
  /// going, which is the opposite of drifting away.
  Future<List<AtRiskMember>> atRiskMembers({
    int quietDays = 21,
    DateTime? asAt,
  }) async {
    final now = asAt ?? DateTime.now();
    final d = await db;

    final windowDays = quietDays * 2;
    final recentFrom = now.subtract(Duration(days: windowDays));
    final earlierFrom = now.subtract(Duration(days: windowDays * 2));

    final rows = await d.rawQuery(
      '''SELECT m.id, m.name, m.member_no, m.phone,
                MAX(c.at) AS last_seen,
                SUM(CASE WHEN c.at >= ? THEN 1 ELSE 0 END) AS recent,
                SUM(CASE WHEN c.at >= ? AND c.at < ? THEN 1 ELSE 0 END)
                  AS earlier
         FROM members m
         JOIN check_ins c ON c.member_id = m.id AND c.allowed = 1
         WHERE m.active = 1
         GROUP BY m.id''',
      [
        recentFrom.toIso8601String(),
        earlierFrom.toIso8601String(),
        recentFrom.toIso8601String(),
      ],
    );

    final out = <AtRiskMember>[];
    for (final row in rows) {
      final lastSeen = DateTime.tryParse((row['last_seen'] ?? '') as String);
      if (lastSeen == null) continue;

      final quietFor = now.difference(lastSeen).inDays;
      if (quietFor < quietDays) continue;

      final recent = (row['recent'] as num).toInt();
      final earlier = (row['earlier'] as num).toInt();
      // Nothing to fall from. A member who came twice in six weeks and has now
      // been quiet for three is behaving normally for them.
      if (earlier <= 1) continue;
      if (recent >= earlier) continue;

      final memberId = row['id'] as int;
      if (!await isCurrent(memberId, on: now)) continue;
      if (await activeHold(memberId, on: now) != null) continue;

      out.add(
        AtRiskMember(
          memberId: memberId,
          name: row['name'] as String,
          memberNo: row['member_no'] as String,
          phone: (row['phone'] ?? '') as String,
          lastSeen: lastSeen,
          quietForDays: quietFor,
          visitsEarlier: earlier,
          visitsRecent: recent,
        ),
      );
    }

    out.sort((a, b) => b.quietForDays.compareTo(a.quietForDays));
    return out;
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

/// Why the door opened, or did not.
class DoorDecision {
  const DoorDecision._(this.allowed, this.reason, this.holdEndsOn);

  factory DoorDecision.allowed() => const DoorDecision._(true, '', null);

  factory DoorDecision.lapsed() =>
      const DoorDecision._(false, 'Membership has lapsed', null);

  factory DoorDecision.onHold(DateTime until) =>
      DoorDecision._(false, 'Membership is on hold', until);

  final bool allowed;
  final String reason;
  final DateTime? holdEndsOn;

  bool get isOnHold => holdEndsOn != null;
}

/// A member who has stopped coming, with the numbers that say so.
class AtRiskMember {
  const AtRiskMember({
    required this.memberId,
    required this.name,
    required this.memberNo,
    required this.phone,
    required this.lastSeen,
    required this.quietForDays,
    required this.visitsEarlier,
    required this.visitsRecent,
  });

  final int memberId;
  final String name;
  final String memberNo;
  final String phone;
  final DateTime lastSeen;
  final int quietForDays;

  /// Visits in the window before last, and in the most recent one. Both are
  /// shown to the front desk rather than a single score, because "was coming
  /// six times, now once" is a sentence a person can act on and a risk
  /// percentage is not.
  final int visitsEarlier;
  final int visitsRecent;
}

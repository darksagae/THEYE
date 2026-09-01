import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:postgres/postgres.dart';
import 'package:sqflite_common/sqlite_api.dart';

import 'cloud_mirror.dart';

/// Mirrors a product's local SQLite database to the company's own cloud
/// Postgres, where the control app and the portal read it.
///
/// This is the online half of every product's two replicas. The rule it exists
/// to keep is that the offline half never waits for it: the app writes to
/// SQLite first and always, and this pushes afterwards. Losing the internet
/// costs you the mirror, never the till.
///
/// It began life inside `pharma_pos` and served exactly one product. Moving it
/// here meant fixing four things that were fine for one pharmacy and would
/// have corrupted or leaked data the moment a second product used it; all four
/// live in [TableMirror], which is pure and tested. What is left here is the
/// transport, deliberately thin.
///
/// ## The allowlist is the safety mechanism
///
/// [configure] takes an explicit list of tables and there is no way to ask for
/// "all of them". That is not a convenience:
///
///  * `produce_system` has a table called `accounts` that is its **staff**
///    table — username, password_hash and password_plain — under a name that
///    collides with the chart of accounts. Enumerating `sqlite_master` would
///    upload plaintext staff passwords on the first sync, and would also make
///    the portal's `/books` fail with a `42703` that its `isMissingTable()`
///    does not catch.
///  * `social_manager.channels` holds OAuth account linkage, and `worker_sync`
///    is the handoff to the publishing worker.
///  * every product's `staff` table holds credentials.
///
/// None of those may leave the premises, and the only reliable way to keep
/// that true as products change is for a person to have written down what does
/// go. [PosCoreSchema] offers [coreTables] as a starting point; the product
/// adds its own.
class CloudSync extends ChangeNotifier {
  CloudSync._();
  static final CloudSync instance = CloudSync._();

  static Future<Database> Function()? _database;
  static List<CloudTable>? _tables;
  static String Function()? _connectionUrl;
  static bool Function()? _enabled;
  static String Function()? _siteId;
  static String Function()? _siteName;

  /// Wires the sync to one product. Call once, in `main`, like
  /// `Ledger.configure`.
  ///
  /// [tables] is the allowlist and must name only tables that exist — a name
  /// that does not resolve throws rather than being skipped, because a table
  /// silently not syncing looks exactly like a table with no rows.
  static void configure({
    required Future<Database> Function() database,
    required List<CloudTable> tables,
    required String Function() connectionUrl,
    required bool Function() enabled,
    required String Function() siteId,
    String Function()? siteName,
  }) {
    _database = database;
    _tables = List.unmodifiable(tables);
    _connectionUrl = connectionUrl;
    _enabled = enabled;
    _siteId = siteId;
    _siteName = siteName ?? siteId;
  }

  /// The eight tables every product has, from [PosCoreSchema].
  ///
  /// `staff` is not among them and never will be. `shifts` is not append-only:
  /// it is updated on sign-out, so a watermark would never carry `logout_at`.
  static const coreTables = [
    CloudTable('shifts'),
    CloudTable('drawer_reconciliations'),
    CloudTable('expenses', appendOnly: true),
    CloudTable('audit_log', appendOnly: true),
    CloudTable('accounts'),
    CloudTable('journal_entries', appendOnly: true),
    CloudTable('journal_lines', appendOnly: true),
  ];

  Connection? _conn;
  Timer? _timer;

  bool _syncing = false;
  DateTime? _lastSyncAt;
  DateTime? _lastAttemptAt;
  String? _lastError;
  int _lastRowCount = 0;

  bool get syncing => _syncing;
  DateTime? get lastSyncAt => _lastSyncAt;
  DateTime? get lastAttemptAt => _lastAttemptAt;
  String? get lastError => _lastError;
  int get lastRowCount => _lastRowCount;

  bool get configured => _database != null;

  /// Whether a push would do anything: the company chose an online mode *and*
  /// somebody typed the connection string.
  bool get enabled => configured && (_enabled?.call() ?? false) && hasUrl;

  bool get hasUrl => (_connectionUrl?.call() ?? '').trim().isNotEmpty;

  String get siteId {
    final s = (_siteId?.call() ?? '').trim();
    return s.isEmpty ? 'main' : s;
  }

  /// A short line for a status badge. Written to be readable by whoever is
  /// standing at the till, not by whoever wrote the sync.
  ///
  /// The version this replaces surfaced nothing at all, so an uplink that had
  /// been failing for a week looked exactly like one that was working.
  String get statusLine {
    if (!configured) return 'Cloud backup is not set up for this product.';
    if (!(_enabled?.call() ?? false)) return 'Offline mode — nothing is sent.';
    if (!hasUrl) {
      return 'Online mode is on, but no cloud database has been set. '
          'Nothing is being backed up.';
    }
    if (_syncing) return 'Sending…';
    final err = _lastError;
    if (err != null) {
      final since = _lastSyncAt;
      return since == null
          ? 'Never reached the cloud. $err'
          : 'Failing since ${_ago(since)}. $err';
    }
    final at = _lastSyncAt;
    if (at == null) return 'Not sent yet.';
    return 'Backed up ${_ago(at)}.';
  }

  static String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return '${d.inDays} days ago';
  }

  // ------------------------------------------------------------ connection

  Future<Connection> _open() async {
    final existing = _conn;
    if (existing != null && existing.isOpen) return existing;

    final raw = (_connectionUrl?.call() ?? '').trim();
    final uri = Uri.parse(raw);
    final userInfo = uri.userInfo.split(':');
    final endpoint = Endpoint(
      host: uri.host,
      port: uri.hasPort ? uri.port : 5432,
      database: uri.pathSegments.isNotEmpty ? uri.pathSegments.first : 'neondb',
      username: userInfo.isNotEmpty ? Uri.decodeComponent(userInfo[0]) : null,
      password: userInfo.length > 1 ? Uri.decodeComponent(userInfo[1]) : null,
    );
    // Neon, and any managed Postgres worth using, requires TLS.
    final conn = await Connection.open(
      endpoint,
      settings: const ConnectionSettings(sslMode: SslMode.require),
    );
    _conn = conn;
    return conn;
  }

  Future<void> close() async {
    _timer?.cancel();
    _timer = null;
    await _conn?.close();
    _conn = null;
  }

  /// Proves the connection string works, without writing anything.
  Future<String?> test() async {
    if (!hasUrl) return 'Set the cloud database URL first';
    try {
      final c = await _open();
      await c.execute('SELECT 1');
      return null;
    } catch (e) {
      return _clean(e);
    }
  }

  // ------------------------------------------------------------- schedule

  /// Pushes on a timer as well as after a sale.
  ///
  /// The version this replaces only ever fired after a completed sale, so a
  /// till that recorded expenses, shifts and a drawer count but sold nothing
  /// all day uploaded nothing all day — and neither did a product with no
  /// sales at all, which is four of the thirteen.
  void startPeriodic([Duration every = const Duration(minutes: 10)]) {
    _timer?.cancel();
    _timer = Timer.periodic(every, (_) => pushQuietly());
  }

  void stopPeriodic() {
    _timer?.cancel();
    _timer = null;
  }

  /// Fire-and-forget. Never throws, so a caller in a payment path cannot be
  /// broken by the network.
  Future<void> pushQuietly() async {
    if (!enabled || _syncing) return;
    try {
      await pushAll();
    } catch (_) {
      // Offline is normal. The next run catches up; that is the whole point
      // of an upsert-based mirror.
    }
  }

  // ----------------------------------------------------------------- push

  /// Mirrors every allowed table. Returns `null` on success, or the error.
  ///
  /// [full] ignores the resume watermarks and re-sends everything. That is the
  /// repair path: if the cloud copy is ever doubted, one full push makes it
  /// right, because every statement is an upsert.
  Future<String?> pushAll({bool full = false}) async {
    if (_syncing) return 'A sync is already running';
    if (!configured) return 'Cloud sync is not configured for this product';
    if (!hasUrl) return 'Set the cloud database URL first';

    _syncing = true;
    _lastError = null;
    _lastAttemptAt = DateTime.now();
    _lastRowCount = 0;
    notifyListeners();

    try {
      final local = await _database!();
      final conn = await _open();
      await _ensureSiteRegistry(conn);

      for (final table in _tables!) {
        _lastRowCount += await _mirror(local, conn, table, full: full);
      }
      _lastSyncAt = DateTime.now();
      return null;
    } catch (e) {
      _lastError = _clean(e);
      return _lastError;
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  /// Registers this site so the control app can list and label them.
  Future<void> _ensureSiteRegistry(Connection conn) async {
    await conn.execute(
      'CREATE TABLE IF NOT EXISTS "branches" '
      "(branch_id TEXT PRIMARY KEY, name TEXT NOT NULL DEFAULT '')",
    );
    await conn.execute(
      'INSERT INTO "branches" (branch_id, name) VALUES (\$1, \$2) '
      'ON CONFLICT (branch_id) DO UPDATE SET name = EXCLUDED.name',
      parameters: [siteId, _siteName?.call() ?? siteId],
    );
  }

  /// Mirrors one table. Returns how many rows it sent.
  Future<int> _mirror(
    Database local,
    Connection conn,
    CloudTable table, {
    required bool full,
  }) async {
    // Quoted: `tables_` and `order` are both real table names in this estate,
    // and PRAGMA takes an identifier rather than a string.
    final info = await local.rawQuery('PRAGMA table_info("${table.name}")');
    final mirror = TableMirror.fromPragma(
      table.name,
      info,
      appendOnly: table.appendOnly,
    );

    await conn.execute(mirror.createTable());

    // Bring an older cloud table up to the local shape before naming its
    // columns in an INSERT.
    final existing = await conn.execute(
      'SELECT column_name FROM information_schema.columns '
      'WHERE table_schema = current_schema() AND table_name = \$1',
      parameters: [table.name],
    );
    final have = {for (final r in existing) r[0] as String};
    for (final ddl in mirror.addMissingColumns(have)) {
      await conn.execute(ddl);
    }

    final resuming = mirror.canResume && !full;
    final from = resuming ? await _watermark(local, table.name) : 0;

    final rows = resuming
        ? await local.query(
            table.name,
            where: '"${mirror.resumeColumn}" > ?',
            whereArgs: [from],
            orderBy: '"${mirror.resumeColumn}"',
          )
        : await local.query(table.name);

    if (rows.isEmpty && mirror.keySource != MirrorKey.snapshot) return 0;

    final batch = mirror.rowsPerStatement;
    await conn.runTx((s) async {
      if (mirror.keySource == MirrorKey.snapshot) {
        // No key means no honest upsert, so the site's rows are replaced.
        // Inside the transaction, so a reader never sees the gap.
        await s.execute(mirror.deleteSite(), parameters: [siteId]);
      }
      for (var i = 0; i < rows.length; i += batch) {
        final slice = rows.sublist(
          i,
          i + batch > rows.length ? rows.length : i + batch,
        );
        await s.execute(
          mirror.upsert(slice.length),
          parameters: mirror.bind(siteId, slice),
        );
      }
    });

    if (resuming && rows.isNotEmpty) {
      final highest = rows.last[mirror.resumeColumn];
      await _setWatermark(local, table.name, (highest as num).toInt());
    }
    return rows.length;
  }

  // ----------------------------------------------------------- watermarks

  /// Where the resume position is kept.
  ///
  /// Local, not in the cloud, and keyed by site as well as table: the position
  /// is a fact about what *this* install has already sent. Asking the cloud
  /// would mean a round trip per table to answer a question the till already
  /// knows.
  static const _stateTable = 'cloud_sync_state';

  Future<void> _ensureStateTable(Database local) async {
    await local.execute(
      'CREATE TABLE IF NOT EXISTS $_stateTable('
      'table_name TEXT NOT NULL, site TEXT NOT NULL, '
      'high_water INTEGER NOT NULL DEFAULT 0, '
      'PRIMARY KEY(table_name, site))',
    );
  }

  Future<int> _watermark(Database local, String table) async {
    await _ensureStateTable(local);
    final rows = await local.query(
      _stateTable,
      columns: ['high_water'],
      where: 'table_name = ? AND site = ?',
      whereArgs: [table, siteId],
      limit: 1,
    );
    if (rows.isEmpty) return 0;
    return (rows.first['high_water'] as num).toInt();
  }

  Future<void> _setWatermark(Database local, String table, int value) async {
    await _ensureStateTable(local);
    await local.insert(
      _stateTable,
      {'table_name': table, 'site': siteId, 'high_water': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Forgets every resume position, so the next push re-sends everything.
  ///
  /// The other half of the repair path, for when the cloud copy has been
  /// truncated or restored from a backup and the watermarks are ahead of it.
  Future<void> forgetProgress() async {
    if (!configured) return;
    final local = await _database!();
    await _ensureStateTable(local);
    await local.delete(_stateTable);
    notifyListeners();
  }

  String _clean(Object e) => e.toString().replaceAll('Exception: ', '');
}

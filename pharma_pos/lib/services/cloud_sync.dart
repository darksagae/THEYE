import 'package:postgres/postgres.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';

/// Mirrors the local SQLite till to the client's own Neon Postgres database.
///
/// This is the "online / both" half of the POS: the till always writes to
/// SQLite first (so it never stops when the internet does), and this service
/// pushes those rows up to Neon where the control app / portal can read them.
/// The push is a full upsert keyed on each table's primary key, so it is safe
/// to run as often as we like and self-heals after an outage.
class CloudSync {
  CloudSync._();
  static final CloudSync instance = CloudSync._();

  Connection? _conn;
  bool syncing = false;
  DateTime? lastSyncAt;
  String? lastError;

  /// Tables mirrored to the cloud. `staff` is deliberately excluded — it holds
  /// password hashes and plaintext the control app never needs and that must
  /// not leave the premises.
  static const _tables = [
    'products',
    'sales',
    'sale_items',
    'sale_payments',
    'loans',
    'loan_payments',
    'expenses',
    'stock_moves',
    'returns',
    'return_items',
    'purchase_orders',
    'purchase_order_items',
    'shifts',
    'audit_log',
    'accounts',
    'journal_entries',
    'journal_lines',
    'drawer_reconciliations',
  ];

  /// Auto-sync (after a sale) only fires when the client is in an online mode
  /// AND has a Neon URL. Manual sync/test only needs the URL.
  bool get enabled =>
      PosConfig.instance.profile.usesCloud && _hasUrl;

  bool get _hasUrl =>
      PosConfig.instance.profile.neonDatabaseUrl.trim().isNotEmpty;

  /// This till's branch id, used to namespace its rows in the shared cloud DB.
  String get _branch {
    final b = PosConfig.instance.profile.branchId.trim();
    return b.isEmpty ? 'main' : b;
  }

  Future<Connection> _open() async {
    final existing = _conn;
    if (existing != null && existing.isOpen) return existing;
    final uri = Uri.parse(PosConfig.instance.profile.neonDatabaseUrl.trim());
    final userInfo = uri.userInfo.split(':');
    final endpoint = Endpoint(
      host: uri.host,
      port: uri.hasPort ? uri.port : 5432,
      database: uri.pathSegments.isNotEmpty ? uri.pathSegments.first : 'neondb',
      username:
          userInfo.isNotEmpty ? Uri.decodeComponent(userInfo[0]) : null,
      password:
          userInfo.length > 1 ? Uri.decodeComponent(userInfo[1]) : null,
    );
    // Neon always requires TLS.
    final conn = await Connection.open(endpoint,
        settings: const ConnectionSettings(sslMode: SslMode.require));
    _conn = conn;
    return conn;
  }

  Future<void> close() async {
    await _conn?.close();
    _conn = null;
  }

  /// Prove the connection string works.
  Future<String?> test() async {
    if (!_hasUrl) return 'Set the Neon database URL first';
    try {
      final c = await _open();
      await c.execute('SELECT 1');
      return null;
    } catch (e) {
      return _clean(e);
    }
  }

  /// Full mirror push. Returns `null` on success or an error string.
  Future<String?> pushAll() async {
    if (syncing) return 'A sync is already running';
    if (!_hasUrl) return 'Set the Neon database URL first';
    syncing = true;
    lastError = null;
    try {
      final local = await PosDatabase.instance.db;
      final conn = await _open();
      await _ensureBranch(conn);
      for (final t in _tables) {
        await _mirrorTable(local, conn, t);
      }
      lastSyncAt = DateTime.now();
      return null;
    } catch (e) {
      lastError = _clean(e);
      return lastError;
    } finally {
      syncing = false;
    }
  }

  /// Fire-and-forget push used after a sale so takings reach the cloud without
  /// blocking the till. Never throws.
  Future<void> pushQuietly() async {
    if (!enabled || syncing) return;
    try {
      await pushAll();
    } catch (_) {
      // Offline is normal; the next manual/auto sync will catch up.
    }
  }

  /// Register this till's branch (id + name) so the control center can list
  /// and label branches.
  Future<void> _ensureBranch(Connection conn) async {
    await conn.execute('CREATE TABLE IF NOT EXISTS "branches" '
        "(branch_id TEXT PRIMARY KEY, name TEXT NOT NULL DEFAULT '')");
    await conn.execute(
      'INSERT INTO "branches" (branch_id, name) VALUES (\$1, \$2) '
      'ON CONFLICT (branch_id) DO UPDATE SET name = EXCLUDED.name',
      parameters: [_branch, PosConfig.instance.profile.branchName],
    );
  }

  /// Ensure one table's schema in Neon (types derived from SQLite, plus a
  /// `branch` column) and upsert every local row keyed on (branch, pk) — so
  /// each branch's rows live side by side without colliding.
  Future<void> _mirrorTable(
      Database local, Connection conn, String table) async {
    final info = await local.rawQuery('PRAGMA table_info($table)');
    if (info.isEmpty) return;
    final cols = [for (final c in info) c['name'] as String];
    final pk = info.firstWhere((c) => (c['pk'] as int) > 0,
        orElse: () => const {'name': 'id'})['name'] as String;

    String pgType(String sqlType) {
      final t = sqlType.toUpperCase();
      if (t.contains('INT')) return 'BIGINT';
      if (t.contains('REAL') || t.contains('FLOA') || t.contains('DOUB')) {
        return 'DOUBLE PRECISION';
      }
      return 'TEXT';
    }

    final colDefs = [
      for (final c in info) '"${c['name']}" ${pgType(c['type'] as String)}'
    ];
    await conn.execute('CREATE TABLE IF NOT EXISTS "$table" '
        "(${colDefs.join(', ')}, \"branch\" TEXT NOT NULL DEFAULT 'main', "
        'PRIMARY KEY ("branch", "$pk"))');

    final rows = await local.query(table);
    if (rows.isEmpty) return;

    // branch leads the column list; the rest mirror the local row.
    final allCols = ['branch', ...cols];
    final colList = allCols.map((c) => '"$c"').join(', ');
    final updates = cols
        .where((c) => c != pk)
        .map((c) => '"$c" = EXCLUDED."$c"')
        .join(', ');
    final onConflict = updates.isEmpty
        ? 'ON CONFLICT ("branch", "$pk") DO NOTHING'
        : 'ON CONFLICT ("branch", "$pk") DO UPDATE SET $updates';

    await conn.runTx((s) async {
      for (final row in rows) {
        final ph =
            List.generate(allCols.length, (i) => '\$${i + 1}').join(', ');
        await s.execute(
          'INSERT INTO "$table" ($colList) VALUES ($ph) $onConflict',
          parameters: [_branch, for (final c in cols) row[c]],
        );
      }
    });
  }

  String _clean(Object e) => e.toString().replaceAll('Exception: ', '');
}

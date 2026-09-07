import 'package:sqflite_common/sqlite_api.dart';

/// Which features this company is allowed to use, and what happens when the
/// till cannot reach the portal to find out.
///
/// The switches are set in the control app and live in the portal, because the
/// point is to restrict a machine the owner is not standing in front of. They
/// are cached here so the till keeps working with no network at all, which is
/// the normal state for most of these shops rather than the exception.
///
/// ## Two rules that decide whether this helps or hurts
///
/// **A till that has never heard from the portal has everything on.** The
/// alternative -- default to off until told otherwise -- means a fresh
/// install, or one that has never had a network, is a till that can do
/// nothing, and the shopkeeper has no way to find out why. An offline product
/// must work offline on the day it is installed.
///
/// **A stale cache keeps its last known set, indefinitely.** Not "everything
/// off after N days": a network outage would then close a shop's till, which
/// is far worse than a restriction taking a few days to land. And not "ignore
/// staleness" either -- the owner turned something off for a reason and needs
/// to know whether it has landed. So the age is recorded and shown, and the
/// control app says "last confirmed by the till 3 days ago" rather than
/// implying the change took effect the moment it was saved.
///
/// The honest summary: this restricts what staff can reach, on a machine that
/// checks in. It is not a security boundary, and nothing about it should be
/// relied on to keep somebody out of data they are sitting next to.
class Features {
  Features._();
  static final Features instance = Features._();

  static Future<Database> Function()? _database;

  /// Everything on, until the portal says otherwise.
  Map<String, bool> _switches = const {};
  DateTime? _confirmedAt;

  static void configure({required Future<Database> Function() database}) {
    _database = database;
  }

  /// The table lives with the other shared tables; see [createTable].
  static const table = 'feature_switches';

  static Future<void> createTable(Database d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS $table(
        feature TEXT PRIMARY KEY,
        enabled INTEGER NOT NULL,
        confirmed_at TEXT NOT NULL)
    ''');
  }

  Future<Database> get _db async {
    final source = _database;
    if (source == null) {
      throw StateError(
        'Features.configure() was never called, so the till cannot read its '
        'own switches.',
      );
    }
    return source();
  }

  /// Reads the cache. Safe to call before any sync has ever happened.
  Future<void> load() async {
    final d = await _db;
    await createTable(d);
    final rows = await d.query(table);
    _switches = {
      for (final r in rows) r['feature'] as String: (r['enabled'] as int) == 1,
    };
    _confirmedAt = rows.isEmpty
        ? null
        : rows
            .map((r) => DateTime.parse(r['confirmed_at'] as String))
            .reduce((a, b) => a.isAfter(b) ? a : b);
  }

  /// Whether a feature may be used.
  ///
  /// Unknown features are on. A product that grows a new screen must not have
  /// it silently disabled on every existing till until somebody remembers to
  /// add a switch for it in the portal.
  bool isOn(String feature) => _switches[feature] ?? true;

  /// Every switch the portal has sent, for a screen that lists them.
  Map<String, bool> get all => Map.unmodifiable(_switches);

  /// When the portal last confirmed these, or null if it never has.
  DateTime? get confirmedAt => _confirmedAt;

  /// How stale the cache is, for the control app to show plainly.
  Duration? get age {
    final at = _confirmedAt;
    return at == null ? null : DateTime.now().difference(at);
  }

  /// Takes a set of switches from the portal and caches it.
  ///
  /// Replaces rather than merges: a feature the portal has stopped sending has
  /// been turned back on, and leaving the old row would keep it restricted
  /// for ever with nothing in the portal explaining why.
  Future<void> applyFromPortal(Map<String, bool> switches) async {
    final d = await _db;
    await createTable(d);
    final now = DateTime.now();
    await d.transaction((txn) async {
      await txn.delete(table);
      for (final entry in switches.entries) {
        await txn.insert(table, {
          'feature': entry.key,
          'enabled': entry.value ? 1 : 0,
          'confirmed_at': now.toIso8601String(),
        });
      }
    });
    _switches = Map.of(switches);
    _confirmedAt = switches.isEmpty ? now : now;
  }

  /// For tests, and for signing out of a machine.
  void forgetInMemory() {
    _switches = const {};
    _confirmedAt = null;
  }
}

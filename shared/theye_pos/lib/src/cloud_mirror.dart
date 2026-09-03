/// How one local table becomes one cloud table — worked out from `PRAGMA
/// table_info` alone, and with no network in sight.
///
/// This is deliberately separate from [CloudSync]. Every decision that can be
/// got wrong lives here — which columns form the key, what the DDL says, how a
/// batch of rows is bound — and all of it is a pure function of the local
/// schema, so it can be tested against a real SQLite database without a
/// Postgres anywhere. The transport half is thin on purpose.
library;

/// Where a mirrored table's key came from.
enum MirrorKey {
  /// The table declares a PRIMARY KEY. Rows upsert on (site, key...).
  declared,

  /// It does not — a view, or a table nobody gave a key. There is no honest
  /// way to upsert those, so the site's rows are replaced wholesale on each
  /// push.
  ///
  /// The version of this that shipped guessed `id` when `PRAGMA table_info`
  /// reported no key, which is how a view whose columns do not include `id`
  /// produced DDL naming a column that does not exist. Replacing a snapshot
  /// is both correct and obviously correct.
  snapshot,
}

/// The column the mirror adds to every cloud table to say which till,
/// campus or block of flats a row came from.
///
/// "Branch" is a till word and `siteId` reads better for a school — but this
/// name is already in a deployed cloud database, in `access_portal`'s schema
/// notes and in the only branch-aware reader there is. Renaming it would buy a
/// better word and cost a migration on live data, so the abstraction says
/// "site" and the column stays `branch`.
const String kSiteColumn = 'branch';

/// Column names that mean a table holds credentials, whatever it is called.
///
/// The allowlist is the first line: a person writes down what leaves the
/// premises. This is the second, and it exists because of one specific
/// landmine — `produce_system` has a table called `accounts` holding
/// `username`, `password_hash` and `password_plain`. It is the **staff** table
/// under a name that collides with the chart of accounts, and `accounts` is a
/// name that belongs on any reasonable allowlist. Somebody would have added
/// it, correctly, and uploaded plaintext staff passwords.
///
/// Matched exactly rather than by substring, so `token_state` — which is a
/// status, not a token — does not trip it.
const Set<String> kCredentialColumns = {
  'password',
  'password_hash',
  'password_plain',
  'passwd',
  'token',
  'access_token',
  'refresh_token',
  'api_key',
  'apikey',
  'secret',
  'client_secret',
  'private_key',
};

/// One table to mirror, and what the sync is allowed to assume about it.
class CloudTable {
  const CloudTable(this.name, {this.appendOnly = false});

  final String name;

  /// Rows are only ever inserted into this table, never updated.
  ///
  /// That promise is what lets the sync resume from the highest key it has
  /// already pushed instead of re-sending the whole table on every run. It is
  /// a promise about the *product's* code, not something that can be checked
  /// here, so it is opt-in per table: `sales` and `audit_log` keep it,
  /// `shifts` cannot (it is updated on sign-out) and neither can `orders`.
  ///
  /// Only meaningful for a table with a single integer primary key.
  final bool appendOnly;

  @override
  String toString() => appendOnly ? '$name (append-only)' : name;
}

/// The plan for mirroring one table.
class TableMirror {
  TableMirror._({
    required this.table,
    required this.siteColumn,
    required this.columns,
    required this.types,
    required this.keyColumns,
    required this.keySource,
    required this.appendOnly,
  });

  /// Reads the plan off `PRAGMA table_info(<table>)`.
  ///
  /// Throws [ArgumentError] on an empty result, which means the table is not
  /// there at all — a product naming a table it does not have is a mistake
  /// worth hearing about rather than a table that quietly never syncs.
  factory TableMirror.fromPragma(
    String table,
    List<Map<String, Object?>> info, {
    String siteColumn = kSiteColumn,
    bool appendOnly = false,
  }) {
    if (info.isEmpty) {
      throw ArgumentError('No such table or view: $table');
    }
    final columns = [for (final c in info) c['name'] as String];
    if (columns.contains(siteColumn)) {
      // The mirror adds this column itself, so a local table already using the
      // name would end up with two of them — or, worse, with the local values
      // silently overwritten by the site id.
      throw ArgumentError(
        '$table already has a "$siteColumn" column; the mirror needs that name',
      );
    }

    final leaking = columns.where(kCredentialColumns.contains).toList();
    if (leaking.isNotEmpty) {
      throw ArgumentError(
        'Refusing to mirror $table: it has ${leaking.join(', ')}. '
        'A table holding credentials does not leave the premises, whatever '
        'it is called.',
      );
    }

    final types = <String, String>{
      for (final c in info)
        c['name'] as String: _pgType((c['type'] ?? '') as String),
    };

    // Every key column, in the order the table declares them.
    //
    // The version that shipped took `firstWhere((c) => c.pk > 0)` — the first
    // key column only. On a composite key that made the conflict target a
    // fragment of the real key, so N rows sharing that fragment collapsed into
    // one. `student_subjects(student_id, subject_id)` would land one row per
    // student, and nothing would say so.
    final declared = [
      for (final c in info)
        if ((c['pk'] as int? ?? 0) > 0) c,
    ]..sort((a, b) => (a['pk'] as int).compareTo(b['pk'] as int));

    return TableMirror._(
      table: table,
      siteColumn: siteColumn,
      columns: columns,
      types: types,
      keyColumns: [for (final c in declared) c['name'] as String],
      keySource: declared.isEmpty ? MirrorKey.snapshot : MirrorKey.declared,
      appendOnly: appendOnly,
    );
  }

  final String table;
  final String siteColumn;
  final List<String> columns;
  final Map<String, String> types;

  /// Empty when [keySource] is [MirrorKey.snapshot].
  final List<String> keyColumns;
  final MirrorKey keySource;
  final bool appendOnly;

  /// Whether this table can be pushed incrementally.
  ///
  /// Needs the product's promise that rows are never updated *and* a single
  /// integer key to count from. Both, or the watermark would skip an edit.
  bool get canResume =>
      appendOnly &&
      keySource == MirrorKey.declared &&
      keyColumns.length == 1 &&
      types[keyColumns.single] == 'BIGINT';

  /// The single integer key column, when [canResume].
  String get resumeColumn => keyColumns.single;

  static String _pgType(String sqlType) {
    final t = sqlType.toUpperCase();
    if (t.contains('INT')) return 'BIGINT';
    if (t.contains('REAL') || t.contains('FLOA') || t.contains('DOUB')) {
      return 'DOUBLE PRECISION';
    }
    return 'TEXT';
  }

  static String _q(String ident) => '"${ident.replaceAll('"', '""')}"';

  /// The table as it should exist in the cloud, if it does not yet.
  ///
  /// A snapshot table gets no primary key at all. Postgres will not accept a
  /// nullable column in one, and a view's columns are all nullable — so the
  /// choice is between a key that cannot be declared and no key, and no key is
  /// the honest one. Nothing upserts against it; [deleteSite] clears the
  /// site's rows first instead.
  String createTable() {
    final defs = [
      for (final c in columns) '${_q(c)} ${types[c]}',
      "${_q(siteColumn)} TEXT NOT NULL DEFAULT 'main'",
    ];
    final key = keySource == MirrorKey.declared
        ? ', PRIMARY KEY (${[siteColumn, ...keyColumns].map(_q).join(', ')})'
        : '';
    return 'CREATE TABLE IF NOT EXISTS ${_q(table)} (${defs.join(', ')}$key)';
  }

  /// Columns this table has locally that the cloud copy is missing.
  ///
  /// Without this the mirror only ever ran `CREATE TABLE IF NOT EXISTS`, so a
  /// column added in a schema bump never reached a cloud table created before
  /// it — and because the insert names every local column, *every subsequent
  /// push failed for ever*. The sync is the DDL owner here; keeping the shape
  /// current is its job, not the portal's.
  ///
  /// [existing] is what `information_schema.columns` reports, lower-cased by
  /// Postgres unless it was quoted on creation — and it always is here, so the
  /// comparison is exact.
  List<String> addMissingColumns(Set<String> existing) => [
        for (final c in columns)
          if (!existing.contains(c))
            'ALTER TABLE ${_q(table)} ADD COLUMN ${_q(c)} ${types[c]}',
        if (!existing.contains(siteColumn))
          'ALTER TABLE ${_q(table)} ADD COLUMN ${_q(siteColumn)} '
              "TEXT NOT NULL DEFAULT 'main'",
      ];

  /// Clears one site's rows. Snapshot tables only.
  String deleteSite() =>
      'DELETE FROM ${_q(table)} WHERE ${_q(siteColumn)} = \$1';

  /// Postgres refuses a statement with more than 65535 bound parameters, and a
  /// wide table hits that sooner than a narrow one. 500 rows is well inside it
  /// for anything realistic and keeps a single failed batch small.
  static const _maxRowsPerStatement = 500;

  int get rowsPerStatement {
    final perRow = columns.length + 1;
    final byLimit = 65535 ~/ perRow;
    return byLimit < _maxRowsPerStatement ? byLimit : _maxRowsPerStatement;
  }

  /// One multi-row INSERT for [rowCount] rows.
  ///
  /// The version that shipped sent one round trip per row inside a
  /// transaction, which is fine for a hundred products and not fine for a
  /// school's attendance table. Same statement, same semantics, two orders of
  /// magnitude fewer round trips.
  String upsert(int rowCount) {
    if (rowCount < 1) throw ArgumentError('Nothing to insert');
    final all = [siteColumn, ...columns];
    final tuples = [
      for (var r = 0; r < rowCount; r++)
        '(${[
          for (var c = 0; c < all.length; c++)
            '\$${r * all.length + c + 1}',
        ].join(', ')})',
    ];
    final sql = StringBuffer()
      ..write('INSERT INTO ${_q(table)} (${all.map(_q).join(', ')}) VALUES ')
      ..write(tuples.join(', '));

    if (keySource == MirrorKey.snapshot) {
      // The site's rows were deleted in the same transaction, so there is
      // nothing to conflict with.
      return sql.toString();
    }

    final target = [siteColumn, ...keyColumns].map(_q).join(', ');
    final updates = [
      for (final c in columns)
        if (!keyColumns.contains(c)) '${_q(c)} = EXCLUDED.${_q(c)}',
    ];
    sql.write(updates.isEmpty
        ? ' ON CONFLICT ($target) DO NOTHING'
        : ' ON CONFLICT ($target) DO UPDATE SET ${updates.join(', ')}');
    return sql.toString();
  }

  /// Values for [upsert], flattened in the order the placeholders expect.
  List<Object?> bind(String site, List<Map<String, Object?>> rows) => [
        for (final row in rows) ...[site, for (final c in columns) row[c]],
      ];
}

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// The mirror's decisions, against real SQLite schemas.
///
/// Every case here is one the shipped version got wrong or could not see, and
/// each fails silently in production: a collapsed composite key looks like a
/// table that simply has fewer rows, DDL naming a column that does not exist
/// looks like an outage, and a missing column makes every push after a schema
/// bump fail with an error nobody is watching for.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;

  setUp(() async {
    db = await databaseFactory.openDatabase(inMemoryDatabasePath);
  });

  tearDown(() async => db.close());

  Future<TableMirror> mirror(String table, {bool appendOnly = false}) async =>
      TableMirror.fromPragma(
        table,
        // Quoted, because `order` and `tables_` are both real table names in
        // this estate and PRAGMA takes an identifier, not a string.
        await db.rawQuery('PRAGMA table_info("$table")'),
        appendOnly: appendOnly,
      );

  group('the key', () {
    test('a single integer primary key upserts on (branch, id)', () async {
      await db.execute('CREATE TABLE sales('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, total REAL NOT NULL)');
      final m = await mirror('sales');

      expect(m.keySource, MirrorKey.declared);
      expect(m.keyColumns, ['id']);
      expect(m.createTable(), contains('PRIMARY KEY ("branch", "id")'));
      expect(m.upsert(1), contains('ON CONFLICT ("branch", "id")'));
    });

    test('a composite key keeps every column, in declared order', () async {
      // social_manager.target_media and secondary_manager.student_subjects are
      // this shape. The shipped sync took the FIRST key column only, so N rows
      // sharing it landed as one — silently.
      await db.execute('CREATE TABLE student_subjects('
          'student_id INTEGER NOT NULL, subject_id INTEGER NOT NULL, '
          'PRIMARY KEY(student_id, subject_id))');
      final m = await mirror('student_subjects');

      expect(m.keyColumns, ['student_id', 'subject_id']);
      expect(
        m.createTable(),
        contains('PRIMARY KEY ("branch", "student_id", "subject_id")'),
      );
      expect(
        m.upsert(1),
        contains('ON CONFLICT ("branch", "student_id", "subject_id")'),
      );
    });

    test('key order follows the declaration, not the column order', () async {
      await db.execute('CREATE TABLE pairing('
          'a TEXT NOT NULL, b TEXT NOT NULL, c TEXT, '
          'PRIMARY KEY(b, a))');
      final m = await mirror('pairing');
      expect(m.keyColumns, ['b', 'a']);
    });

    test('a keyless table becomes a snapshot rather than a guess', () async {
      // property_manager has a view in its schema. PRAGMA table_info reports
      // pk = 0 for every column of one, and the shipped code fell back to a
      // column literally named "id" — which a view need not have, so the DDL
      // named a column that did not exist.
      await db.execute('CREATE TABLE leases('
          'id INTEGER PRIMARY KEY, rent REAL NOT NULL, active INTEGER)');
      await db.execute('CREATE VIEW active_leases AS '
          'SELECT rent, active FROM leases WHERE active = 1');
      final m = await mirror('active_leases');

      expect(m.keySource, MirrorKey.snapshot);
      expect(m.keyColumns, isEmpty);
      expect(m.createTable(), isNot(contains('PRIMARY KEY')));
      expect(m.createTable(), isNot(contains('"id"')));
      expect(m.upsert(1), isNot(contains('ON CONFLICT')));
      expect(m.deleteSite(), 'DELETE FROM "active_leases" WHERE "branch" = \$1');
    });

    test('a table with no key at all is a snapshot too', () async {
      await db.execute('CREATE TABLE readings(at TEXT, value REAL)');
      final m = await mirror('readings');
      expect(m.keySource, MirrorKey.snapshot);
    });

    test('a key-only table conflicts to DO NOTHING', () async {
      await db.execute('CREATE TABLE tag(a TEXT, b TEXT, PRIMARY KEY(a, b))');
      final m = await mirror('tag');
      expect(m.upsert(1), endsWith('DO NOTHING'));
    });
  });

  group('refusals', () {
    test('a table that is not there is an error, not a silent skip', () async {
      expect(
        () async => mirror('nope'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('a local column called branch is refused', () async {
      // Otherwise the mirror's own column and the product's would collide, and
      // the site id would overwrite the product's values.
      await db.execute('CREATE TABLE visits('
          'id INTEGER PRIMARY KEY, branch TEXT NOT NULL)');
      expect(() async => mirror('visits'), throwsA(isA<ArgumentError>()));
    });
  });

  group('credentials never leave the premises', () {
    test('a staff table named accounts is refused', () async {
      // produce_system really does have this. `accounts` belongs on any
      // reasonable allowlist — it is the chart of accounts in every other
      // product — so somebody would have added it, correctly, and uploaded
      // plaintext staff passwords on the first sync.
      await db.execute('CREATE TABLE accounts('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, username TEXT NOT NULL, '
          'password_hash TEXT NOT NULL, password_plain TEXT NOT NULL, '
          'role TEXT NOT NULL)');

      expect(
        () async => mirror('accounts'),
        throwsA(isA<ArgumentError>().having(
          (e) => e.message, 'message', contains('password_hash'))),
      );
    });

    test('the real chart of accounts is fine', () async {
      await db.execute('CREATE TABLE accounts('
          'code TEXT PRIMARY KEY, name TEXT NOT NULL, kind TEXT NOT NULL)');
      final m = await mirror('accounts');
      expect(m.keyColumns, ['code']);
    });

    test('staff itself is refused', () async {
      await db.execute('CREATE TABLE staff('
          'id INTEGER PRIMARY KEY, username TEXT, password_hash TEXT)');
      expect(() async => mirror('staff'), throwsA(isA<ArgumentError>()));
    });

    test('token_state is a status, not a token', () async {
      // social_manager.channels. It is excluded by the allowlist rather than
      // by this check, and a substring match here would have been a false
      // positive that hid that distinction.
      await db.execute('CREATE TABLE channels('
          'id INTEGER PRIMARY KEY, platform TEXT, token_state TEXT)');
      final m = await mirror('channels');
      expect(m.columns, contains('token_state'));
    });

    test('an api key column is refused whatever the table is called',
        () async {
      await db.execute('CREATE TABLE settings_('
          'id INTEGER PRIMARY KEY, api_key TEXT)');
      expect(() async => mirror('settings_'), throwsA(isA<ArgumentError>()));
    });
  });

  group('types', () {
    test('SQLite affinity maps onto Postgres', () async {
      await db.execute('CREATE TABLE mix('
          'id INTEGER PRIMARY KEY, qty INT, price REAL, weight DOUBLE, '
          'ratio FLOAT, name TEXT, note VARCHAR(40), blob_ish BLOB)');
      final m = await mirror('mix');
      expect(m.types['id'], 'BIGINT');
      expect(m.types['qty'], 'BIGINT');
      expect(m.types['price'], 'DOUBLE PRECISION');
      expect(m.types['weight'], 'DOUBLE PRECISION');
      expect(m.types['ratio'], 'DOUBLE PRECISION');
      expect(m.types['name'], 'TEXT');
      expect(m.types['note'], 'TEXT');
      expect(m.types['blob_ish'], 'TEXT');
    });
  });

  group('schema migration', () {
    test('a column added in a later version reaches an older cloud table',
        () async {
      // The whole failure this fixes: CREATE TABLE IF NOT EXISTS does nothing
      // to a table that already exists, so v2's new column never appeared and
      // every insert after the bump failed for ever.
      await db.execute('CREATE TABLE shifts('
          'id INTEGER PRIMARY KEY, username TEXT NOT NULL, '
          'login_at TEXT NOT NULL, logout_at TEXT)');
      final m = await mirror('shifts');

      final ddl = m.addMissingColumns(
        {'id', 'username', 'login_at', 'branch'},
      );
      expect(ddl, [
        'ALTER TABLE "shifts" ADD COLUMN "logout_at" TEXT',
      ]);
    });

    test('the site column is added to a table that predates it', () async {
      await db.execute('CREATE TABLE expenses(id INTEGER PRIMARY KEY)');
      final m = await mirror('expenses');
      expect(
        m.addMissingColumns({'id'}),
        ['ALTER TABLE "expenses" ADD COLUMN "branch" TEXT NOT NULL DEFAULT \'main\''],
      );
    });

    test('nothing to do when the cloud copy is current', () async {
      await db.execute('CREATE TABLE expenses(id INTEGER PRIMARY KEY, x TEXT)');
      final m = await mirror('expenses');
      expect(m.addMissingColumns({'id', 'x', 'branch'}), isEmpty);
    });
  });

  group('batching', () {
    test('one statement carries many rows', () async {
      await db.execute('CREATE TABLE t(id INTEGER PRIMARY KEY, a TEXT)');
      final m = await mirror('t');
      final sql = m.upsert(3);

      expect(sql, contains('VALUES (\$1, \$2, \$3), (\$4, \$5, \$6), '
          '(\$7, \$8, \$9)'));
      expect(sql, contains('INSERT INTO "t" ("branch", "id", "a")'));
    });

    test('bind flattens rows in placeholder order', () async {
      await db.execute('CREATE TABLE t(id INTEGER PRIMARY KEY, a TEXT)');
      final m = await mirror('t');
      expect(
        m.bind('nakawa', [
          {'id': 1, 'a': 'x'},
          {'id': 2, 'a': 'y'},
        ]),
        ['nakawa', 1, 'x', 'nakawa', 2, 'y'],
      );
    });

    test('a wide table batches fewer rows, to stay under 65535 params',
        () async {
      final cols = [for (var i = 0; i < 200; i++) 'c$i TEXT'].join(', ');
      await db.execute('CREATE TABLE wide(id INTEGER PRIMARY KEY, $cols)');
      final m = await mirror('wide');

      expect(m.rowsPerStatement * (m.columns.length + 1),
          lessThanOrEqualTo(65535));
      expect(m.rowsPerStatement, lessThan(500));
    });

    test('a narrow table is capped at 500 rather than 65535', () async {
      await db.execute('CREATE TABLE t(id INTEGER PRIMARY KEY)');
      final m = await mirror('t');
      expect(m.rowsPerStatement, 500);
    });

    test('an empty batch is refused rather than sent', () async {
      await db.execute('CREATE TABLE t(id INTEGER PRIMARY KEY)');
      final m = await mirror('t');
      expect(() => m.upsert(0), throwsA(isA<ArgumentError>()));
    });
  });

  group('resuming', () {
    test('an append-only table with one integer key can resume', () async {
      await db.execute('CREATE TABLE audit_log('
          'id INTEGER PRIMARY KEY AUTOINCREMENT, at TEXT NOT NULL)');
      final m = await mirror('audit_log', appendOnly: true);
      expect(m.canResume, isTrue);
      expect(m.resumeColumn, 'id');
    });

    test('a table nobody promised is append-only does not', () async {
      await db.execute('CREATE TABLE shifts('
          'id INTEGER PRIMARY KEY, logout_at TEXT)');
      // shifts is updated on sign-out, so a watermark would skip that edit.
      expect((await mirror('shifts')).canResume, isFalse);
    });

    test('a composite key cannot resume even when append-only', () async {
      await db.execute('CREATE TABLE post_media('
          'post_id INTEGER, media_id INTEGER, PRIMARY KEY(post_id, media_id))');
      expect((await mirror('post_media', appendOnly: true)).canResume, isFalse);
    });

    test('a text key cannot resume', () async {
      await db.execute('CREATE TABLE policy(platform TEXT PRIMARY KEY)');
      expect((await mirror('policy', appendOnly: true)).canResume, isFalse);
    });
  });

  group('identifiers', () {
    test('a table whose name needs quoting is quoted', () async {
      // restaurant_manager really does have a table called `tables_`, and a
      // product could reasonably have one called `order`.
      await db.execute('CREATE TABLE "order"(id INTEGER PRIMARY KEY)');
      final m = await mirror('order');
      expect(m.createTable(), startsWith('CREATE TABLE IF NOT EXISTS "order" '));
      expect(m.upsert(1), contains('INSERT INTO "order"'));
    });
  });
}

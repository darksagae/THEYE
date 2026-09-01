import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// What the sync does without a network.
///
/// Nothing here opens a Postgres connection: the parts that need one are a
/// thin wrapper over [TableMirror], which has its own tests. What is worth
/// pinning down here is when the sync decides to do nothing, and whether it
/// says so — because the failure this replaces was an uplink that had been
/// broken for a week and looked, at the till, exactly like one that worked.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  var mode = OperationMode.offlineOnly;
  var url = '';
  var site = '';

  setUp(() async {
    db = await databaseFactory.openDatabase(inMemoryDatabasePath);
    mode = OperationMode.offlineOnly;
    url = '';
    site = '';
    CloudSync.configure(
      database: () async => db,
      tables: CloudSync.coreTables,
      connectionUrl: () => url,
      enabled: () => mode != OperationMode.offlineOnly,
      siteId: () => site,
      siteName: () => 'Nakawa',
    );
  });

  tearDown(() async => db.close());

  final sync = CloudSync.instance;

  group('when it does nothing', () {
    test('offline mode sends nothing, whatever else is set', () {
      url = 'postgresql://u:p@host/db';
      expect(sync.enabled, isFalse);
      expect(sync.statusLine, 'Offline mode — nothing is sent.');
    });

    test('an online mode with no address is called out, not ignored', () {
      mode = OperationMode.both;
      expect(sync.enabled, isFalse);
      expect(sync.hasUrl, isFalse);
      // The exact case a buyer could previously finish setup in.
      expect(sync.statusLine, contains('no cloud database has been set'));
      expect(sync.statusLine, contains('Nothing is being backed up'));
    });

    test('a push with no address returns why', () async {
      mode = OperationMode.both;
      expect(await sync.pushAll(), 'Set the cloud database URL first');
      expect(await sync.test(), 'Set the cloud database URL first');
    });

    test('pushQuietly does not even try when disabled', () async {
      // Compared rather than asserted against null: CloudSync is a singleton
      // and an earlier test may have left an error on it. What matters is that
      // this call changed nothing, which is what "did not try" looks like from
      // outside.
      final before = (sync.lastError, sync.lastAttemptAt);
      await sync.pushQuietly();
      expect((sync.lastError, sync.lastAttemptAt), before);
    });
  });

  group('the site id', () {
    test('empty reads as main, so a single shop is never asked', () {
      expect(sync.siteId, 'main');
    });

    test('whitespace is not a site name', () {
      site = '   ';
      expect(sync.siteId, 'main');
    });

    test('what was typed, otherwise', () {
      site = 'nakawa';
      expect(sync.siteId, 'nakawa');
    });
  });

  group('the allowlist', () {
    test('the core set never names staff', () {
      final names = CloudSync.coreTables.map((t) => t.name);
      expect(names, isNot(contains('staff')));
    });

    test('shifts is not append-only, because sign-out updates it', () {
      // A watermark on shifts would push the row at sign-in and never carry
      // logout_at — which is the column that says the shift ended.
      final shifts = CloudSync.coreTables.firstWhere((t) => t.name == 'shifts');
      expect(shifts.appendOnly, isFalse);
    });

    test('the ledger tables are append-only', () {
      for (final name in ['journal_entries', 'journal_lines', 'audit_log']) {
        final t = CloudSync.coreTables.firstWhere((t) => t.name == name);
        expect(t.appendOnly, isTrue, reason: '$name is never rewritten');
      }
    });

    test('accounts is not append-only: a chart of accounts is edited', () {
      final t = CloudSync.coreTables.firstWhere((t) => t.name == 'accounts');
      expect(t.appendOnly, isFalse);
    });

    test('the core list cannot be added to at run time', () {
      // It is a const list, so nothing can quietly append `staff` to the set
      // every product starts from.
      expect(
        () => CloudSync.coreTables.add(const CloudTable('staff')),
        throwsUnsupportedError,
      );
    });
  });

  group('resume state', () {
    test('forgetting progress is safe before anything has run', () async {
      await sync.forgetProgress();
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' "
        "AND name='cloud_sync_state'",
      );
      expect(tables, hasLength(1));
    });

    test('forgetting progress clears what was recorded', () async {
      await sync.forgetProgress();
      await db.insert('cloud_sync_state', {
        'table_name': 'sales',
        'site': 'main',
        'high_water': 42,
      });
      expect(await db.query('cloud_sync_state'), hasLength(1));

      await sync.forgetProgress();
      expect(await db.query('cloud_sync_state'), isEmpty);
    });

    test('progress is per site, so moving a till does not skip rows',
        () async {
      await sync.forgetProgress();
      await db.insert('cloud_sync_state',
          {'table_name': 'sales', 'site': 'main', 'high_water': 10});
      await db.insert('cloud_sync_state',
          {'table_name': 'sales', 'site': 'nakawa', 'high_water': 3});
      expect(await db.query('cloud_sync_state'), hasLength(2));
    });
  });

  group('status', () {
    test('configure is what makes it usable', () {
      expect(sync.configured, isTrue);
    });

    test('an online uplink reports on itself in plain words', () {
      mode = OperationMode.both;
      url = 'postgresql://u:p@host/db';
      // No connection is opened here; the line is built from recorded state.
      expect(
        sync.statusLine,
        anyOf(
          contains('Not sent yet'),
          contains('Backed up'),
          contains('Never reached'),
          contains('Failing since'),
        ),
      );
    });
  });
}

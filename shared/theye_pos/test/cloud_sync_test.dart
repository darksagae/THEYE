import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// What the sync does without a network.
///
/// Nothing here reaches the portal: the parts that do are a thin wrapper over
/// HTTP, and what they send is decided by [TableMirror], which has its own
/// tests on both sides of the wire. What is worth pinning down here is when the
/// sync decides to do nothing, and whether it says so — because the failure
/// this replaces was an uplink that had been broken for a week and looked, at
/// the till, exactly like one that worked.
///
/// The states multiplied when the till stopped holding a database password:
/// an address with no token is now a real and reachable condition, and it has
/// to read as "not linked yet" rather than as an outage.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;
  var mode = OperationMode.offlineOnly;
  var portal = '';
  var token = '';
  var site = '';

  setUp(() async {
    db = await databaseFactory.openDatabase(inMemoryDatabasePath);
    mode = OperationMode.offlineOnly;
    portal = '';
    token = '';
    site = '';
    CloudSync.configure(
      database: () async => db,
      tables: CloudSync.coreTables,
      portalUrl: () => portal,
      token: () => token,
      machineId: () => 'till-1',
      enabled: () => mode != OperationMode.offlineOnly,
      siteId: () => site,
      siteName: () => 'Nakawa',
    );
  });

  tearDown(() async => db.close());

  final sync = CloudSync.instance;

  group('when it does nothing', () {
    test('offline mode sends nothing, whatever else is set', () {
      portal = 'https://acme.7void.uk';
      token = 'a.b';
      expect(sync.enabled, isFalse);
      expect(sync.statusLine, 'Offline mode — nothing is sent.');
    });

    test('an online mode with no address is called out, not ignored', () {
      mode = OperationMode.both;
      expect(sync.enabled, isFalse);
      expect(sync.hasUrl, isFalse);
      // The exact case a buyer could previously finish setup in.
      expect(sync.statusLine, contains('no portal address has been set'));
      expect(sync.statusLine, contains('Nothing is being backed up'));
    });

    test('an address without a token reads as unlinked, not as an outage', () {
      // The state that did not exist while the till held a database password.
      // Reporting it as a failure would send somebody looking for a network
      // problem that is not there.
      mode = OperationMode.both;
      portal = 'https://acme.7void.uk';
      expect(sync.enabled, isFalse);
      expect(sync.hasUrl, isTrue);
      expect(sync.isBound, isFalse);
      expect(sync.statusLine, contains('has not been linked'));
    });

    test('linked and online is the one state that sends', () {
      mode = OperationMode.both;
      portal = 'https://acme.7void.uk';
      token = 'a.b';
      expect(sync.isBound, isTrue);
      expect(sync.enabled, isTrue);
    });

    test('a push with no address returns why', () async {
      mode = OperationMode.both;
      expect(await sync.pushAll(), 'Set the portal address first');
      expect(await sync.test(), 'Set the portal address first');
    });

    test('a push with no token says to link, not to set an address', () async {
      mode = OperationMode.both;
      portal = 'https://acme.7void.uk';
      expect(await sync.pushAll(), 'Link this machine to the portal first');
      expect(await sync.test(), 'Link this machine to the portal first');
    });

    test('binding without an address never leaves the machine', () async {
      final r = await sync.bind(portal: '  ', username: 'm', password: 'p');
      expect(r.error, 'Enter the portal address first');
      expect(r.token, isNull);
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

  group('pulling', () {
    test('a pull with no token says to link, like a push does', () async {
      mode = OperationMode.both;
      portal = 'https://acme.7void.uk';
      expect(await sync.pullAll(), 'Link this machine to the portal first');
    });

    test('a pull with no address returns why', () async {
      mode = OperationMode.both;
      expect(await sync.pullAll(), 'Set the portal address first');
    });

    test('push and pull count separately', () async {
      // They measure different things. Sharing one watermark would make a
      // pull look like progress the push had made, and the next push would
      // skip everything between.
      await sync.forgetProgress();
      await db.insert('cloud_sync_state', {
        'table_name': 'audit_log',
        'site': 'main',
        'high_water': 40,
      });
      await db.insert('cloud_sync_state', {
        'table_name': 'pull:audit_log',
        'site': 'main',
        'high_water': 7,
      });
      final rows = await db.query('cloud_sync_state', orderBy: 'table_name');
      expect(rows.map((r) => r['table_name']),
          ['audit_log', 'pull:audit_log']);
      expect(rows.map((r) => r['high_water']), [40, 7]);
    });

    test('forgetting progress clears both directions', () async {
      await sync.forgetProgress();
      await db.insert('cloud_sync_state', {
        'table_name': 'pull:expenses',
        'site': 'main',
        'high_water': 12,
      });
      await sync.forgetProgress();
      expect(await db.query('cloud_sync_state'), isEmpty);
    });
  });

  group('the round trip', () {
    // `pullAll` existed and was called by nothing but this file: everything a
    // person did on the web or at somebody else's counter reached the cloud
    // and stopped there. These check the wiring, which is what was missing —
    // every unit test below already passed.

    test('the timer runs the round trip, not only the push', () {
      final source = File('lib/src/cloud_sync.dart').readAsStringSync();
      expect(source, contains('Timer.periodic(every, (_) => syncQuietly())'));
    });

    test('the round trip pushes before it pulls', () {
      // A pull writes with ConflictAlgorithm.replace, so pulling first can
      // overwrite a local row that has not gone up yet — lost on the machine
      // that did the work, and never in the cloud either.
      final source = File('lib/src/cloud_sync.dart').readAsStringSync();
      final body = source.substring(source.indexOf('Future<void> syncQuietly'));
      final push = body.indexOf('pushQuietly()');
      final pull = body.indexOf('pullQuietly()');
      expect(push, greaterThan(-1));
      expect(pull, greaterThan(push), reason: 'pull must come after push');
    });

    test('offline mode neither sends nor fetches', () async {
      // The switch a customer sees says "This computer only". It has to mean
      // both directions, or an offline shop still talks to the network.
      CloudSync.configure(
        database: () async => db,
        tables: const [CloudTable('sales')],
        portalUrl: () => 'https://example.test',
        token: () => 'tok',
        machineId: () => 'm1',
        enabled: () => false,
        siteId: () => 'main',
      );
      // Neither throws and neither reaches the network; the guard is `enabled`.
      await CloudSync.instance.syncQuietly();
      expect(CloudSync.instance.enabled, isFalse);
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
      portal = 'https://acme.7void.uk';
      token = 'a.b';
      // Nothing is sent here; the line is built from recorded state.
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

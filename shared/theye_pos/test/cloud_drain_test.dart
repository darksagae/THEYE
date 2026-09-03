import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/cloud.dart';

/// The drain, over HTTP, against a server that answers like the portal.
///
/// The unit tests above it prove `CloudCommands.apply` writes the right row,
/// and the wiring tests prove something calls `drainCommands`. Neither would
/// notice if the request went to the wrong path, read the wrong key out of the
/// answer, or acknowledged with a body the portal rejects — and any one of
/// those makes the whole downlink dead while every other test stays green.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late HttpServer server;
  late Database db;
  late List<String> hits;
  late List<int> acknowledged;
  late List<Map<String, Object?>> queue;

  setUp(() async {
    CloudCommands.resetForTest();
    hits = [];
    acknowledged = [];
    queue = [];

    db = await databaseFactory.openDatabase(inMemoryDatabasePath);
    await db.execute('''
      CREATE TABLE expenses(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        description TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'general',
        amount REAL NOT NULL,
        operator TEXT NOT NULL,
        at TEXT NOT NULL
      )
    ''');

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      hits.add('${req.method} ${req.uri.path}');
      req.response.headers.contentType = ContentType.json;

      if (req.uri.path == '/api/sync/commands' && req.method == 'GET') {
        // The portal's own shape: `{ commands: [...] }` with `payload` as an
        // object, `command` as the name, `id` as a number.
        req.response.write(jsonEncode({'commands': queue}));
      } else if (req.uri.path == '/api/sync/commands') {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
        final ids = (body['ids'] as List).cast<int>();
        acknowledged.addAll(ids);
        queue.removeWhere((c) => ids.contains(c['id']));
        req.response.write(jsonEncode({'acknowledged': ids.length}));
      } else {
        req.response.statusCode = 404;
        req.response.write(jsonEncode({'error': 'no such route'}));
      }
      await req.response.close();
    });

    CloudSync.configure(
      database: () async => db,
      tables: const [CloudTable('expenses', appendOnly: true)],
      portalUrl: () => 'http://127.0.0.1:${server.port}',
      token: () => 'a-machine-token',
      machineId: () => 'till-1',
      enabled: () => true,
      siteId: () => 'main',
    );
  });

  tearDown(() async {
    await server.close(force: true);
    await db.close();
  });

  Map<String, Object?> expense(int id, String what, num amount) => {
        'id': id,
        'command': 'record_expense',
        'payload': {
          'description': what,
          'category': 'utilities',
          'amount': amount,
          'operator': 'miriam',
          'at': '2026-09-02T10:00:00.000Z',
        },
        'created_at': '2026-09-02T10:00:00.000Z',
      };

  test('an empty queue is one call and no writes', () async {
    expect(await CloudSync.instance.drainCommands(), 0);
    expect(hits, ['GET /api/sync/commands']);
    expect(await db.query('expenses'), isEmpty);
  });

  test('an expense arrives, is written, and is acknowledged', () async {
    queue.add(expense(1, 'Generator fuel', 40000));
    expect(await CloudSync.instance.drainCommands(), 1);

    final rows = await db.query('expenses');
    expect(rows, hasLength(1));
    expect(rows.first['description'], 'Generator fuel');
    expect(rows.first['amount'], 40000.0);
    expect(rows.first['operator'], 'miriam');

    expect(acknowledged, [1],
        reason: 'the portal must be told, or it sends it again');
    expect(hits, ['GET /api/sync/commands', 'POST /api/sync/commands']);
  });

  test('several are carried out and acknowledged in one call', () async {
    queue..add(expense(1, 'Fuel', 40000))..add(expense(2, 'Airtime', 5000));
    expect(await CloudSync.instance.drainCommands(), 2);
    expect(acknowledged, [1, 2]);
    expect(hits.where((h) => h.startsWith('POST')), hasLength(1),
        reason: 'one acknowledgement, not one per command');
  });

  test('an instruction this build does not know is left in the queue', () async {
    queue.add({'id': 9, 'command': 'issue_refund', 'payload': {}});
    expect(await CloudSync.instance.drainCommands(), 0);
    expect(acknowledged, isEmpty);
    expect(queue, hasLength(1),
        reason: 'it must still be there for a newer build');
    expect(CloudSync.instance.lastError, contains('update the app'));
  });

  test('one bad instruction does not block the one behind it', () async {
    CloudCommands.register('explode', (_, __) async => throw StateError('no'));
    queue..add({'id': 1, 'command': 'explode', 'payload': {}})
         ..add(expense(2, 'Fuel', 40000));
    expect(await CloudSync.instance.drainCommands(), 1);
    expect(acknowledged, [2]);
    expect((await db.query('expenses')).first['description'], 'Fuel');
  });

  test('a repeat delivery is acknowledged again and written once', () async {
    // What happens when the acknowledgement is lost on the way back: the
    // portal still has the command and offers it on the next sync.
    queue.add(expense(1, 'Fuel', 40000));
    await CloudSync.instance.drainCommands();
    queue.add(expense(1, 'Fuel', 40000));
    expect(await CloudSync.instance.drainCommands(), 1);
    expect(await db.query('expenses'), hasLength(1),
        reason: 'a lost reply must not cost somebody a second expense');
    expect(acknowledged, [1, 1]);
  });

  test('a re-send instruction clears the watermarks and arms a full push', () async {
    await db.execute('CREATE TABLE cloud_sync_state('
        'table_name TEXT NOT NULL, site TEXT NOT NULL, '
        'high_water INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(table_name, site))');
    await db.insert('cloud_sync_state',
        {'table_name': 'expenses', 'site': 'main', 'high_water': 42});

    queue.add({'id': 3, 'command': 'resync', 'payload': {}});
    expect(await CloudSync.instance.drainCommands(), 1);
    expect(await db.query('cloud_sync_state'), isEmpty,
        reason: 'a watermark left in place would re-send nothing');
    expect(CloudSync.instance.fullPushPending, isTrue);
    expect(acknowledged, [3]);
  });

  test('a portal that refuses throws rather than reporting success', () async {
    // Every other failure here is swallowed on purpose. This one is not: a
    // revoked token or an expired subscription has to reach the status card.
    await server.close(force: true);
    await expectLater(CloudSync.instance.drainCommands(), throwsA(anything));
  });
}

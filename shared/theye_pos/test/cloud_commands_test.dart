import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/cloud.dart';

/// The downlink, which is what makes the webs able to write.
///
/// Every test here would have passed against a queue nothing ever read, so the
/// first group checks the wiring rather than the behaviour. That is the third
/// time this estate has had a working feature reachable from nothing, and the
/// only defence that has caught it is a test that reads the source.
void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  late Database db;

  setUp(() async {
    CloudCommands.resetForTest();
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
  });

  tearDown(() async => db.close());

  CloudCommand expense(int id, {String what = 'Fuel', num amount = 40000}) =>
      CloudCommand(id: id, name: 'record_expense', payload: {
        'description': what,
        'category': 'transport',
        'amount': amount,
        'operator': 'aisha',
        'at': '2026-09-02T10:00:00.000Z',
      });

  group('the wiring', () {
    final sync = File('lib/src/cloud_sync.dart').readAsStringSync();

    test('the queue is actually read by the sync, not only by test()', () {
      // It was written when the portal was, and for its whole life the only
      // reader was `test()`, which fetched the rows to prove the portal
      // answered and discarded them. A password reset queued `sync_users` that
      // no machine ever collected.
      expect(sync, contains('drainCommands()'));
      expect(sync, contains("_post('/api/sync/commands'"));
    });

    test('the drain runs on the timer, not only when somebody asks', () {
      expect(sync, contains('await drainQuietly();'));
      final order = sync.indexOf('await drainQuietly();');
      final push = sync.indexOf('await pushQuietly();', order);
      expect(push, greaterThan(order),
          reason: 'draining after the push delays the write a whole cycle');
    });
  });

  group('carrying one out', () {
    test('an expense from the web lands with this machine\'s own id', () async {
      // The whole reason a web write is an instruction: the mirror is keyed on
      // (branch, id) and only this database may allocate the id.
      expect(await CloudCommands.apply(db, expense(1)), isTrue);
      final rows = await db.query('expenses');
      expect(rows, hasLength(1));
      expect(rows.first['description'], 'Fuel');
      expect(rows.first['operator'], 'aisha');
      expect(rows.first['amount'], 40000.0);
      expect(rows.first['id'], isNotNull);
    });

    test('a repeat delivery does not double somebody\'s books', () async {
      // The portal marks a command delivered only when the till says it has
      // it, so a reply lost on the way back means the same instruction arrives
      // again. Without the log that is a second expense, and nothing anywhere
      // would ever flag it.
      await CloudCommands.apply(db, expense(1));
      final again = await CloudCommands.apply(db, expense(1));
      expect(again, isTrue, reason: 'a repeat is still acknowledged');
      expect(await db.query('expenses'), hasLength(1));
    });

    test('two different instructions both land', () async {
      await CloudCommands.apply(db, expense(1, what: 'Fuel'));
      await CloudCommands.apply(db, expense(2, what: 'Airtime'));
      expect(await db.query('expenses'), hasLength(2));
    });

    test('an unknown instruction is left in the queue, not swallowed', () async {
      // An older till meeting an instruction a newer portal knows about must
      // leave it for the update. Acknowledging it would lose what somebody
      // asked for, silently and for good.
      final applied = await CloudCommands.apply(
        db, const CloudCommand(id: 5, name: 'issue_refund', payload: {}));
      expect(applied, isFalse);
      expect(await CloudCommands.alreadyApplied(db, 5), isFalse);
    });

    test('a handler that throws leaves the command unacknowledged', () async {
      CloudCommands.register('explode', (_, __) async => throw StateError('no'));
      await expectLater(
        CloudCommands.apply(db, const CloudCommand(
            id: 6, name: 'explode', payload: {})),
        throwsA(isA<StateError>()),
      );
      expect(await CloudCommands.alreadyApplied(db, 6), isFalse,
          reason: 'marked done only after the handler returns');
    });

    test('a product can add its own', () async {
      var seen = '';
      CloudCommands.register('greet', (_, c) async => seen = c.string('who'));
      await CloudCommands.apply(
        db, const CloudCommand(id: 7, name: 'greet', payload: {'who': 'Brian'}));
      expect(seen, 'Brian');
    });
  });

  group('reading what arrived', () {
    test('a payload that came back as text is read the same as an object', () {
      // Neon's driver decodes jsonb; a proxy that re-encodes it would not.
      final asText = CloudCommand.fromJson({
        'id': 1,
        'command': 'record_expense',
        'payload': '{"description":"Fuel","amount":250}',
      });
      expect(asText.string('description'), 'Fuel');
      expect(asText.money('amount'), 250.0);
    });

    test('a missing payload is empty, not a crash', () {
      final c = CloudCommand.fromJson({'id': 1, 'command': 'resync'});
      expect(c.payload, isEmpty);
      expect(c.string('anything'), '');
      expect(c.money('amount'), 0);
    });

    test('an amount sent as a string is still money', () {
      expect(
        CloudCommand.fromJson({
          'id': 1, 'command': 'record_expense',
          'payload': {'amount': '1234.57'},
        }).money('amount'),
        1234.57,
      );
    });
  });
}

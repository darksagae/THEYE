import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:theye_pos/theye_pos.dart';

/// What the till is allowed to do, and what it does when it cannot ask.
///
/// The offline behaviour is the whole design. Most of these shops are offline
/// most of the time, so the failure modes here are not edge cases -- they are
/// Tuesday.
void main() {
  late Directory tmp;
  late Database db;
  final features = Features.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    databaseFactory = databaseFactoryFfi;
    tmp = Directory.systemTemp.createTempSync('feat_');
    db = await databaseFactory.openDatabase('${tmp.path}/t.db');
    await Features.createTable(db);
    Features.configure(database: () async => db);
    features.forgetInMemory();
  });

  tearDown(() async {
    await db.close();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('a till that has never heard from the portal has everything on',
      () async {
    // A fresh install, or one that has never had a network. Defaulting to off
    // would be a till that can do nothing on the day it is installed, with
    // nothing on screen explaining why.
    await features.load();
    expect(features.isOn('reports'), isTrue);
    expect(features.isOn('anything at all'), isTrue);
    expect(features.confirmedAt, isNull);
  });

  test('a feature the portal has never mentioned is on', () async {
    // A product that grows a new screen must not have it silently disabled on
    // every existing till until somebody adds a switch for it.
    await features.applyFromPortal({'reports': false});
    expect(features.isOn('reports'), isFalse);
    expect(features.isOn('a_screen_added_next_year'), isTrue);
  });

  test('the switches survive a restart with no network', () async {
    await features.applyFromPortal({'reports': false, 'expenses': true});

    // Restart: nothing in memory, no portal reachable.
    features.forgetInMemory();
    expect(features.isOn('reports'), isTrue,
        reason: 'in-memory only, before load, everything is on');

    await features.load();
    expect(features.isOn('reports'), isFalse,
        reason: 'the cache is what makes this work offline at all');
    expect(features.isOn('expenses'), isTrue);
    expect(features.confirmedAt, isNotNull);
  });

  test('a stale cache keeps its last known set rather than closing the till',
      () async {
    // Turning everything off after N days would mean a network outage shuts a
    // shop. That is far worse than a restriction taking a few days to land.
    await features.applyFromPortal({'reports': false, 'expenses': true});
    await db.update(
      Features.table,
      {'confirmed_at': DateTime.now()
          .subtract(const Duration(days: 90))
          .toIso8601String()},
    );

    features.forgetInMemory();
    await features.load();
    expect(features.isOn('reports'), isFalse,
        reason: 'ninety days offline must not silently re-enable anything');
    // The assertion that actually catches an expiry rule: a feature that was
    // ON has to stay on. Checking only the disabled one passes just as
    // happily when the cache expires everything to off, which would shut the
    // shop over a network outage.
    expect(features.isOn('expenses'), isTrue,
        reason: 'a stale cache must not disable what the owner left enabled');
    expect(features.age!.inDays, greaterThanOrEqualTo(89),
        reason: 'the age is recorded so the control app can show it');
  });

  test('a feature the portal stops sending goes back on', () async {
    // Replace, not merge. A switch removed in the portal that lingered here
    // would keep a feature restricted for ever with nothing explaining why.
    await features.applyFromPortal({'reports': false, 'expenses': false});
    await features.applyFromPortal({'expenses': false});

    features.forgetInMemory();
    await features.load();
    expect(features.isOn('reports'), isTrue);
    expect(features.isOn('expenses'), isFalse);
  });

  test('an empty set from the portal turns everything back on', () async {
    await features.applyFromPortal({'reports': false});
    await features.applyFromPortal({});

    features.forgetInMemory();
    await features.load();
    expect(features.isOn('reports'), isTrue);
  });

  test('the full set is readable, for a screen that lists them', () async {
    await features.applyFromPortal({'reports': false, 'expenses': true});
    expect(features.all, {'reports': false, 'expenses': true});
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:theye_pos/theye_pos.dart';

/// What a guest session must be true of, stated as tests rather than as a
/// promise in a comment.
///
/// The whole arrangement exists to keep one guarantee: somebody working at a
/// machine that is not theirs never touches the owner's records, and leaves
/// nothing of their own behind. Both halves fail silently — an owner would not
/// notice a stranger's rows in their database until they printed a report, and
/// a guest's leftover scratch file is invisible until somebody goes looking in
/// temp.
void main() {
  setUp(() async {
    await GuestSession.end();
    await GuestSession.discardIfInterrupted('TestProduct');
  });

  tearDown(() async => GuestSession.end());

  group('where a guest writes', () {
    test('the scratch database is nowhere near the owner\'s data', () {
      final scratch = GuestSession.scratchDatabaseFile('SchoolManager');
      expect(scratch, startsWith(Directory.systemTemp.path));
      // The two paths this must never be under, on either platform.
      expect(scratch, isNot(contains('Theye')));
      expect(scratch.toLowerCase(), isNot(contains('public')));
    });

    test('two products do not share one scratch file', () {
      // Both open on one machine is normal — a pharmacy that also runs the
      // supermarket till. One file would mean one product reading the other's
      // schema, which fails in ways nobody would attribute to guest mode.
      expect(
        GuestSession.scratchDatabaseFile('PharmaPos'),
        isNot(GuestSession.scratchDatabaseFile('SupermarketPos')),
      );
    });
  });

  group('the session', () {
    test('nobody is a guest until somebody is', () {
      expect(GuestSession.isActive, isFalse);
      expect(GuestSession.username, isNull);
    });

    test('starting names the visitor, ending forgets them', () async {
      await GuestSession.start(
        username: 'grace',
        product: 'TestProduct',
        seed: () async {},
      );
      expect(GuestSession.isActive, isTrue);
      expect(GuestSession.username, 'grace');

      await GuestSession.end();
      expect(GuestSession.isActive, isFalse);
      expect(GuestSession.username, isNull);
    });

    test('a seed that fails ends the session rather than half-starting it',
        () async {
      // Otherwise the app sits pointed at an empty scratch database, showing a
      // shop with no stock and no sales, and nothing says the portal was
      // unreachable.
      await expectLater(
        GuestSession.start(
          username: 'grace',
          product: 'TestProduct',
          seed: () async => throw Exception('no network'),
        ),
        throwsA(isA<Exception>()),
      );
      expect(GuestSession.isActive, isFalse);
    });
  });

  group('leaving nothing behind', () {
    test('ending deletes the scratch database', () async {
      final path = GuestSession.scratchDatabaseFile('TestProduct');
      await GuestSession.start(
        username: 'grace',
        product: 'TestProduct',
        seed: () async => File(path).writeAsString('records'),
      );
      expect(File(path).existsSync(), isTrue);

      await GuestSession.end();
      expect(File(path).existsSync(), isFalse);
    });

    test('a session that was never signed out of is cleared at startup',
        () async {
      // The app was closed, or it crashed. On the next launch the guest's
      // records are still in temp for the machine's owner to find.
      final path = GuestSession.scratchDatabaseFile('TestProduct');
      await File(path).writeAsString('a guest who never signed out');

      await GuestSession.discardIfInterrupted('TestProduct');
      expect(File(path).existsSync(), isFalse);
    });

    test('SQLite\'s sidecar files go too', () async {
      // A journal or WAL left behind carries rows the database file does not,
      // and the next guest would open a database with somebody else's
      // uncommitted work in it.
      final base = GuestSession.scratchDatabaseFile('TestProduct');
      for (final suffix in ['', '-journal', '-wal', '-shm']) {
        await File('$base$suffix').writeAsString('x');
      }

      await GuestSession.discardIfInterrupted('TestProduct');
      for (final suffix in ['', '-journal', '-wal', '-shm']) {
        expect(File('$base$suffix').existsSync(), isFalse, reason: suffix);
      }
    });

    test('startup does not delete the database of a live session', () async {
      // discardIfInterrupted runs on every launch, and a product that opens
      // twice must not pull the file out from under a guest who is working.
      final path = GuestSession.scratchDatabaseFile('TestProduct');
      await GuestSession.start(
        username: 'grace',
        product: 'TestProduct',
        seed: () async => File(path).writeAsString('records'),
      );

      await GuestSession.discardIfInterrupted('TestProduct');
      expect(File(path).existsSync(), isTrue);
    });
  });
}

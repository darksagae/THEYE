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
  group('the door', () {
    // These check the wiring, which is what was missing. Every test below
    // already passed while `GuestSession.start()` was called by nothing: the
    // machinery for working at somebody else's machine existed and there was
    // no way in.

    test('something calls start()', () {
      final src = File('lib/src/guest_sign_in.dart').readAsStringSync();
      expect(src, contains('GuestSession.start('));
    });

    test('the login screen offers it, and only when there is a portal', () {
      // A machine that has never been linked has nowhere to check a visitor's
      // password. A button that always fails is worse than no button.
      final src = File('lib/src/login_screen.dart').readAsStringSync();
      expect(src, contains('_signInAsVisitor'));
      expect(src, contains('PosConfig.instance.profile.usesCloud'));
    });

    test('signing out ends the session, so nothing is left in temp', () {
      final src = File('lib/src/pos_shell.dart').readAsStringSync();
      expect(src, contains('GuestSession.end()'));
    });

    test('a guest never becomes a manager at somebody else\'s counter', () {
      // Their own shop may have made them one. A manager's screens here show
      // *this* counter's settings, and a visitor has no business in them.
      final src = File('lib/src/login_screen.dart').readAsStringSync();
      final block = src.substring(src.indexOf('_signInAsVisitor'));
      expect(block.substring(0, block.indexOf('Future<void> _signIn()')),
          contains("role = 'staff'"));
    });

    test('the guest pull names their own site, not the host machine\'s', () {
      // The pull route defaults to the caller's own machine, which for a
      // visitor is the borrowed one — leaving it to default would seed them
      // with the host's takings, the exact thing guest mode prevents.
      final src = File('lib/src/guest_sign_in.dart').readAsStringSync();
      expect(src, contains('site:'));
      expect(src, contains("answer['site']"));
    });

    test('the borrowed token is always put back', () {
      // Leaving it set would have the host machine syncing as the visitor.
      final src = File('lib/src/cloud_sync.dart').readAsStringSync();
      final block = src.substring(src.indexOf('pullAsGuest'));
      final finallyAt = block.indexOf('} finally {');
      expect(finallyAt, greaterThan(-1));
      expect(block.substring(finallyAt), contains('_borrowedToken = null'));
    });
  });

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

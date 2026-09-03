import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movie_box/db/movie_box_database.dart';
import 'package:movie_box/models/models.dart';
import 'package:movie_box/services/catalogue_import.dart';
import 'package:movie_box/widgets/back_shortcut.dart';
import 'package:movie_box/widgets/focus_ring.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  group('WatchProgress.percent', () {
    test('reports how far through a title the viewer is', () {
      final p = WatchProgress(
        titleId: 1,
        positionSeconds: 300,
        durationSeconds: 1000,
      );
      expect(p.percent, 30);
    });

    test('survives a zero duration', () {
      // A stream that has not reported its length yet arrives here with
      // duration 0. Dividing by it would take out the Continue Watching rail
      // for every title, so this is guarded rather than assumed.
      final p = WatchProgress(
        titleId: 1,
        positionSeconds: 10,
        durationSeconds: 0,
      );
      expect(p.percent, 0);
    });

    test('clamps a position past the end', () {
      final p = WatchProgress(
        titleId: 1,
        positionSeconds: 1200,
        durationSeconds: 1000,
      );
      expect(p.percent, 100);
    });
  });

  group('MediaTitle.validate', () {
    test('a movie with no source is rejected', () {
      expect(MediaTitle(name: 'Orphan').validate(), isNotNull);
    });

    test('a series with no source of its own is fine', () {
      // Its episodes carry the sources.
      final t = MediaTitle(name: 'A Series', kind: TitleKind.series);
      expect(t.validate(), isNull);
    });

    test('rejects an implausible year', () {
      final t = MediaTitle(name: 'Film', year: 12, sourcePath: '/a.mp4');
      expect(t.validate(), contains('release year'));
    });

    test('rejects a rating outside 0-10', () {
      final t = MediaTitle(name: 'Film', rating: 42, sourcePath: '/a.mp4');
      expect(t.validate(), contains('between 0 and 10'));
    });

    test('round-trips through a database row', () {
      final t = MediaTitle(
        name: 'The Last House',
        year: 2026,
        rating: 7.1,
        genres: ['Drama', 'Mystery'],
        sourcePath: '/media/last-house.mkv',
      );
      final back = MediaTitle.fromRow({...t.toRow(), 'id': 1});
      expect(back.name, 'The Last House');
      expect(back.year, 2026);
      expect(back.rating, 7.1);
      expect(back.genres, ['Drama', 'Mystery']);
    });
  });

  group('filename parsing', () {
    // Folder-scan catalogues are built from whatever the operator named their
    // files, which is usually release-scene noise.
    test('strips release metadata from a name', () {
      final dir = Directory.systemTemp.createTempSync('mb_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/The.Last.House.2026.1080p.x265.mkv')
        ..writeAsStringSync('x');
      expect(CatalogueImport.debugNameFromFilename(file.path), 'The Last House');
      expect(CatalogueImport.debugYearFromFilename(file.path), 2026);
    });

    test('falls back to the bare filename when there is no metadata', () {
      expect(CatalogueImport.debugNameFromFilename('/x/Holiday.mp4'), 'Holiday');
      expect(CatalogueImport.debugYearFromFilename('/x/Holiday.mp4'), isNull);
    });
  });

  group('artwork discovery', () {
    // Without this a folder scan sets no poster at all and every card in the
    // app falls back to title text. Nothing is downloaded — this only finds
    // files the operator already has.
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('art_'));
    tearDown(() => dir.deleteSync(recursive: true));

    File touch(String relative) {
      final f = File('${dir.path}/$relative');
      f.parent.createSync(recursive: true);
      return f..writeAsStringSync('x');
    }

    test('finds a poster sharing the video basename', () {
      final video = touch('The Last House.mkv');
      final poster = touch('The Last House.jpg');
      expect(CatalogueImport.findArtwork(video.path), poster.path);
    });

    test('finds poster.jpg for a one-film-per-folder library', () {
      final video = touch('Film/movie.mp4');
      final poster = touch('Film/poster.jpg');
      expect(CatalogueImport.findArtwork(video.path), poster.path);
    });

    test('finds a posters/ sibling directory', () {
      final video = touch('Holiday.mp4');
      final poster = touch('posters/Holiday.png');
      expect(CatalogueImport.findArtwork(video.path), poster.path);
    });

    test('prefers the exact basename over a generic poster.jpg', () {
      final video = touch('Holiday.mp4');
      final exact = touch('Holiday.jpg');
      touch('poster.jpg');
      expect(CatalogueImport.findArtwork(video.path), exact.path);
    });

    test('backdrops use their own names', () {
      final video = touch('Holiday.mp4');
      final backdrop = touch('Holiday-backdrop.jpg');
      expect(
        CatalogueImport.findArtwork(video.path, suffix: '-backdrop'),
        backdrop.path,
      );
    });

    test('returns null rather than guessing when there is nothing', () {
      final video = touch('Holiday.mp4');
      expect(CatalogueImport.findArtwork(video.path), isNull);
    });
  });

  group('database', () {
    late Directory tmp;

    setUpAll(sqfliteFfiInit);

    setUp(() async {
      databaseFactory = databaseFactoryFfi;
      tmp = Directory.systemTemp.createTempSync('mb_db_');
      // Every test gets its own file. TheyeStorage points at a real, stable
      // location by design, so without this the suite shares one database with
      // every previous run and the row counts drift.
      MovieBoxDatabase.debugDatabasePath = '${tmp.path}/test.db';
    });

    tearDown(() async {
      await MovieBoxDatabase.instance.close();
      MovieBoxDatabase.debugDatabasePath = null;
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test('seeds the nav sections on create', () async {
      final db = MovieBoxDatabase.instance;
      final categories = await db.categories();
      expect(
        categories.map((c) => c.name),
        containsAll(['Movies', 'TV Series', 'Anime', 'Kids', 'Short']),
      );
    });

    test('rejects an invalid title rather than storing it', () async {
      final db = MovieBoxDatabase.instance;
      await expectLater(
        db.upsertTitle(MediaTitle(name: 'No source')),
        throwsArgumentError,
      );
    });

    test('saving progress twice updates one row, not two', () async {
      // The whole point of resume: pausing repeatedly must not accumulate rows.
      final db = MovieBoxDatabase.instance;
      final id = await db.upsertTitle(
        MediaTitle(name: 'Resumable', sourcePath: '/a.mp4'),
      );

      await db.saveProgress(
        WatchProgress(
          titleId: id,
          positionSeconds: 100,
          durationSeconds: 1000,
        ),
      );
      await db.saveProgress(
        WatchProgress(
          titleId: id,
          positionSeconds: 300,
          durationSeconds: 1000,
        ),
      );

      final progress = await db.progressFor(id);
      expect(progress!.positionSeconds, 300);
      expect(progress.percent, 30);

      final resume = await db.continueWatching();
      expect(resume.where((e) => e.title.id == id), hasLength(1));
    });

    test('a finished title drops off Continue Watching', () async {
      final db = MovieBoxDatabase.instance;
      final id = await db.upsertTitle(
        MediaTitle(name: 'Finished', sourcePath: '/b.mp4'),
      );
      await db.saveProgress(
        WatchProgress(
          titleId: id,
          positionSeconds: 990,
          durationSeconds: 1000,
        ),
      );

      final resume = await db.continueWatching(finishedAtPercent: 95);
      expect(resume.where((e) => e.title.id == id), isEmpty);
    });

    test('an untouched title never appears on Continue Watching', () async {
      final db = MovieBoxDatabase.instance;
      final id = await db.upsertTitle(
        MediaTitle(name: 'Unwatched', sourcePath: '/c.mp4'),
      );
      final resume = await db.continueWatching();
      expect(resume.where((e) => e.title.id == id), isEmpty);
    });

    test('my list toggles on and off', () async {
      final db = MovieBoxDatabase.instance;
      final id = await db.upsertTitle(
        MediaTitle(name: 'Listed', sourcePath: '/d.mp4'),
      );
      expect(await db.isInMyList(id), isFalse);
      await db.toggleMyList(id);
      expect(await db.isInMyList(id), isTrue);
      await db.toggleMyList(id);
      expect(await db.isInMyList(id), isFalse);
    });

    test('search matches on a partial name', () async {
      final db = MovieBoxDatabase.instance;
      await db.upsertTitle(
        MediaTitle(name: 'The Devil\'s Mouth', sourcePath: '/e.mp4'),
      );
      expect(await db.search('devil'), hasLength(1));
      expect(await db.search('nothing here'), isEmpty);
    });
  });

  group('FocusRing', () {
    testWidgets('activates on Enter, as a remote OK button does', (
      tester,
    ) async {
      var pressed = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FocusRing(
              autofocus: true,
              onPressed: () => pressed++,
              child: const SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(pressed, 1);
    });

    testWidgets('takes focus so the first arrow press has somewhere to go', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FocusRing(
              autofocus: true,
              onPressed: () {},
              child: const SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final node = Focus.of(
        tester.element(find.byType(SizedBox).first),
        scopeOk: true,
      );
      expect(node.hasFocus, isTrue);
    });
  });

  group('BackShortcut', () {
    // The bug this covers: every pushed screen in Movie Box is a bare Scaffold
    // with no app bar, so before BackShortcut a desktop user who opened
    // Settings had no way back at all short of killing the app.
    Future<void> pumpPushed(WidgetTester tester, Widget screen) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => screen),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('Escape leaves a pushed screen', (tester) async {
      await pumpPushed(
        tester,
        const BackShortcut(child: Scaffold(body: Text('pushed'))),
      );
      expect(find.text('pushed'), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.text('pushed'), findsNothing);
    });

    testWidgets('the back chip leaves a pushed screen', (tester) async {
      // The keyboard route is not one a mouse user will find, so the visible
      // control is tested separately rather than assumed to follow.
      await pumpPushed(
        tester,
        const BackShortcut(
          child: Scaffold(
            body: Column(children: [BackChip(), Text('pushed')]),
          ),
        ),
      );

      await tester.tap(find.byType(BackChip));
      await tester.pumpAndSettle();

      expect(find.text('pushed'), findsNothing);
    });

    testWidgets('the wrapper never steals a card\'s focus', (tester) async {
      // It autofocuses so the shortcut works on a screen with nothing
      // focusable, but a rail that autofocuses its first poster must still win
      // — otherwise the first arrow press on a television goes nowhere.
      final node = FocusNode();
      addTearDown(node.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: BackShortcut(
            child: Scaffold(
              body: Focus(focusNode: node, autofocus: true, child: const Text('card')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(node.hasFocus, isTrue);
    });
  });

}

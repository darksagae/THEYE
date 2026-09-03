import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:movie_box/config/movie_box_config.dart';
import 'package:movie_box/db/movie_box_database.dart';
import 'package:movie_box/models/models.dart';
import 'package:movie_box/services/archive_org_source.dart';
import 'package:movie_box/services/catalogue_import.dart';
import 'package:movie_box/services/tmdb_client.dart';
import 'package:movie_box/widgets/artwork_image.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A client that answers from a canned table and counts what it was asked.
///
/// The counting is the point of several of these tests: the cache's whole job
/// is to stop a rescan re-issuing a request per file, and that is only
/// observable by watching how many requests actually go out.
class _Recorder {
  _Recorder(this.responses);

  final Map<String, String> responses;
  final List<Uri> requests = [];

  http.Client get client => MockClient((request) async {
    requests.add(request.url);
    for (final entry in responses.entries) {
      if (request.url.toString().contains(entry.key)) {
        return http.Response(entry.value, 200);
      }
    }
    return http.Response('{}', 404);
  });
}

void main() {
  group('TmdbMatch parsing', () {
    test('reads a movie search result', () {
      final match = TmdbMatch.fromApi({
        'id': 550,
        'title': 'Fight Club',
        'release_date': '1999-10-15',
        'vote_average': 8.4,
        'overview': 'An insomniac office worker.',
        'genre_ids': [18, 53],
        'poster_path': '/poster.jpg',
        'backdrop_path': '/backdrop.jpg',
      });

      expect(match!.tmdbId, 550);
      expect(match.name, 'Fight Club');
      expect(match.year, 1999);
      expect(match.rating, 8.4);
      expect(match.genres, ['Drama', 'Thriller']);
      expect(match.posterUrl, 'https://image.tmdb.org/t/p/w500/poster.jpg');
    });

    test('reads a series result, which names its fields differently', () {
      // TMDB calls it `title`/`release_date` for films and `name`/
      // `first_air_date` for series. One parser has to handle both or the
      // series half of the catalogue comes back blank.
      final match = TmdbMatch.fromApi({
        'id': 1399,
        'name': 'Game of Thrones',
        'first_air_date': '2011-04-17',
        'genres': [
          {'id': 10765, 'name': 'Sci-Fi & Fantasy'},
        ],
      });

      expect(match!.name, 'Game of Thrones');
      expect(match.year, 2011);
      expect(match.genres, ['Sci-Fi & Fantasy']);
    });

    test('refuses an entry with no id or no name', () {
      expect(TmdbMatch.fromApi({'title': 'Nameless id'}), isNull);
      expect(TmdbMatch.fromApi({'id': 1, 'title': '   '}), isNull);
    });

    test('survives a round trip through the cache payload', () {
      const original = TmdbMatch(
        tmdbId: 7,
        name: 'Seven',
        year: 1995,
        rating: 8.3,
        genres: ['Crime'],
        posterUrlPath: '/p.jpg',
      );
      final restored = TmdbMatch.fromJson(
        jsonDecode(jsonEncode(original.toJson())) as Map<String, dynamic>,
      );
      expect(restored.tmdbId, 7);
      expect(restored.year, 1995);
      expect(restored.genres, ['Crime']);
      expect(restored.posterUrlPath, '/p.jpg');
    });
  });

  group('artworkProvider', () {
    test('treats an http reference as a network image', () {
      expect(
        artworkProvider('https://archive.org/services/img/x'),
        isA<NetworkImage>(),
      );
    });

    test('returns nothing for a path that is not on disk', () {
      // The card then draws the title text. A provider pointing at a missing
      // file would throw during paint instead.
      expect(artworkProvider('/no/such/poster.jpg'), isNull);
      expect(artworkProvider(''), isNull);
      expect(artworkProvider(null), isNull);
    });

    test('reads a real file from disk', () {
      final dir = Directory.systemTemp.createTempSync('mb_art_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/poster.jpg')..writeAsBytesSync([1, 2, 3]);
      expect(artworkProvider(file.path), isNotNull);
    });
  });

  group('Internet Archive parsing', () {
    test('reads durations in both shapes the Archive uses', () {
      expect(ArchiveOrgSource.debugSeconds('4646.42'), 4646);
      expect(ArchiveOrgSource.debugSeconds('1:17:26'), 4646);
      expect(ArchiveOrgSource.debugSeconds('12:30'), 750);
      expect(ArchiveOrgSource.debugSeconds(null), isNull);
      expect(ArchiveOrgSource.debugSeconds('not a length'), isNull);
    });

    test('strips the HTML the Archive puts in descriptions', () {
      // Descriptions routinely carry an <a href> to IMDb. Rendered raw, the
      // viewer sees the markup.
      expect(
        ArchiveOrgSource.debugStripHtml(
          'Four shorts.\n\nSee <a href="http://imdb.com" rel="ugc">IMDb</a>',
        ),
        'Four shorts. See IMDb',
      );
    });

    test('accepts a title field that arrives as a list', () {
      // An Archive item may carry the same field more than once, and then the
      // search API returns an array where it usually returns a string.
      final item = ArchiveOrgSource.debugItemFromDoc({
        'identifier': 'x',
        'title': ['Part One', 'Part Two'],
        'year': 1938,
      });
      expect(item!.name, 'Part One Part Two');
      expect(item.year, 1938);
    });

    test('drops an implausible year rather than storing it', () {
      final item = ArchiveOrgSource.debugItemFromDoc({
        'identifier': 'x',
        'title': 'Scan artefact',
        'year': 20250,
      });
      expect(item!.year, isNull);
    });
  });

  group('ArchiveOrgSource.browse scope', () {
    // The scope decides which corner of the Archive is searched. Getting it
    // wrong is invisible in the UI -- a rail that quietly shows the wrong
    // library, or the operator's own uploads never appearing at all -- so
    // these assert on the URL that actually goes out.
    const emptyResult = '{"response":{"docs":[]}}';

    Future<Uri> urlFor({String query = '', String? scope}) async {
      final recorder = _Recorder({'advancedsearch': emptyResult});
      final source = ArchiveOrgSource(httpClient: recorder.client);
      await (scope == null
          ? source.browse(query: query)
          : source.browse(query: query, scope: scope));
      return recorder.requests.single;
    }

    test('defaults to the public-domain feature films', () async {
      final url = Uri.decodeFull((await urlFor()).toString());
      expect(url, contains('collection:(feature_films)'));
      expect(url, contains('mediatype:(movies)'));
    });

    test('a custom scope replaces the collection, keeping mediatype', () async {
      final url = Uri.decodeFull(
        (await urlFor(scope: 'subject:("theyemoviebox")')).toString(),
      );
      expect(url, contains('subject:("theyemoviebox")'));
      expect(url, contains('mediatype:(movies)'));
      expect(
        url,
        isNot(contains('feature_films')),
        reason: 'the operator asked for their own uploads, not the '
            'public-domain collection',
      );
    });

    test('a blank scope falls back rather than searching everything', () async {
      // An operator who clears the Settings field, or types only spaces,
      // would otherwise get `AND mediatype:(movies)` with no collection at
      // all -- every film on the Archive, most of which this cannot play.
      final url = Uri.decodeFull((await urlFor(scope: '   ')).toString());
      expect(url, contains('collection:(feature_films)'));
    });

    test('a search term narrows the custom scope, not the default', () async {
      final url = Uri.decodeFull(
        (await urlFor(
          query: 'nosferatu',
          scope: 'uploader:("films@example.com")',
        )).toString(),
      );
      expect(url, contains('uploader:("films@example.com")'));
      expect(url, contains('title:(nosferatu)'));
      expect(url, isNot(contains('feature_films')));
    });
  });

  group('ArchiveOrgSource.resolve', () {
    test('picks the h.264 derivative and builds a download URL', () async {
      final recorder = _Recorder({
        '/metadata/': jsonEncode({
          'metadata': {'date': '1938'},
          'files': [
            {'format': 'MP3', 'name': 'a.mp3'},
            {'format': 'Ogg Video', 'name': 'a.ogv', 'length': '10'},
            {'format': 'h.264', 'name': 'a movie.mp4', 'length': '4646.42'},
          ],
        }),
      });
      final source = ArchiveOrgSource(httpClient: recorder.client);

      final title = await source.resolve(
        const ArchiveItem(identifier: 'chaplin', name: 'Chaplin', year: 1938),
      );

      expect(
        title!.sourceUri,
        'https://archive.org/download/chaplin/a%20movie.mp4',
      );
      expect(title.durationSeconds, 4646);
      expect(title.isPlayable, isTrue);
    });

    test('returns nothing when the item has no video at all', () async {
      // `feature_films` contains stills and audio-only uploads. A catalogue
      // entry that cannot open is worse than a missing one.
      final recorder = _Recorder({
        '/metadata/': jsonEncode({
          'files': [
            {'format': 'JPEG', 'name': 'cover.jpg'},
          ],
        }),
      });
      final source = ArchiveOrgSource(httpClient: recorder.client);
      expect(
        await source.resolve(const ArchiveItem(identifier: 'x', name: 'X')),
        isNull,
      );
    });

    test('returns nothing rather than throwing when the request fails', () {
      final source = ArchiveOrgSource(
        httpClient: MockClient((_) async => throw const SocketException('down')),
      );
      expect(
        source.resolve(const ArchiveItem(identifier: 'x', name: 'X')),
        completion(isNull),
      );
    });
  });

  group('TmdbClient', () {
    late Directory tmp;

    setUpAll(sqfliteFfiInit);

    setUp(() {
      databaseFactory = databaseFactoryFfi;
      tmp = Directory.systemTemp.createTempSync('mb_tmdb_');
      MovieBoxDatabase.debugDatabasePath = '${tmp.path}/test.db';
    });

    tearDown(() async {
      await MovieBoxDatabase.instance.close();
      MovieBoxDatabase.debugDatabasePath = null;
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      MovieBoxConfig.instance.profile.tmdbApiKey = '';
    });

    String searchBody(String name) => jsonEncode({
      'results': [
        {
          'id': 42,
          'title': name,
          'release_date': '2001-01-01',
          'vote_average': 7.5,
          'overview': 'From TMDB.',
          'genre_ids': [35],
          'poster_path': '/p.jpg',
        },
      ],
    });

    test('makes no request at all without a key', () async {
      final recorder = _Recorder({});
      final client = TmdbClient(apiKey: '  ', httpClient: recorder.client);

      expect(client.enabled, isFalse);
      expect(await client.search('Anything'), isNull);
      expect(await client.trending(), isEmpty);
      expect(recorder.requests, isEmpty);
    });

    test('finds a title and sends the key and year as query parameters',
        () async {
      final recorder = _Recorder({'/search/movie': searchBody('Amelie')});
      final client = TmdbClient(apiKey: 'k123', httpClient: recorder.client);

      final match = await client.search('Amelie', year: 2001);

      expect(match!.name, 'Amelie');
      expect(match.rating, 7.5);
      expect(recorder.requests.single.queryParameters['api_key'], 'k123');
      expect(recorder.requests.single.queryParameters['year'], '2001');
    });

    test('a repeated lookup is served from the cache, not the network',
        () async {
      final recorder = _Recorder({'/search/movie': searchBody('Amelie')});
      final client = TmdbClient(apiKey: 'k', httpClient: recorder.client);

      await client.search('Amelie', year: 2001);
      final second = await client.search('Amelie', year: 2001);

      expect(second!.name, 'Amelie');
      expect(recorder.requests, hasLength(1));
    });

    test('a miss is cached too, so a rescan does not re-ask', () async {
      // The library that makes this matter is a folder of family videos: every
      // file misses, and without caching misses each rescan costs one request
      // per file, forever.
      final recorder = _Recorder({'/search/movie': jsonEncode({'results': []})});
      final client = TmdbClient(apiKey: 'k', httpClient: recorder.client);

      expect(await client.search('Christmas 2019'), isNull);
      expect(await client.search('Christmas 2019'), isNull);
      expect(recorder.requests, hasLength(1));
    });

    test('a failed request is not cached, so it retries next time', () async {
      // The opposite of the case above: an outage must not poison the cache
      // for thirty days.
      final recorder = _Recorder({});      // everything 404s
      final client = TmdbClient(apiKey: 'k', httpClient: recorder.client);

      expect(await client.search('Amelie'), isNull);
      expect(await client.search('Amelie'), isNull);
      expect(recorder.requests, hasLength(2));
    });

    test('a dead network degrades to null instead of throwing', () async {
      final client = TmdbClient(
        apiKey: 'k',
        httpClient: MockClient((_) async => throw const SocketException('down')),
      );
      expect(await client.search('Amelie'), isNull);
      expect(await client.trending(), isEmpty);
    });

    test('trending returns display titles that are never playable', () async {
      final recorder = _Recorder({
        '/trending/movie/week': jsonEncode({
          'results': [
            {'id': 1, 'title': 'One', 'poster_path': '/a.jpg'},
            {'id': 2, 'title': 'Two'},
          ],
        }),
      });
      final client = TmdbClient(apiKey: 'k', httpClient: recorder.client);

      final trending = await client.trending();

      expect(trending.map((m) => m.name), ['One', 'Two']);
      // The discover screen renders these as cards. If one ever validated as a
      // real title it could be saved, and the catalogue would then list a film
      // the app cannot open.
      expect(trending.first.toDisplayTitle().isPlayable, isFalse);
      expect(trending.first.toDisplayTitle().validate(), isNotNull);
    });

    test('downloading artwork is a no-op when there is no artwork', () async {
      final recorder = _Recorder({});
      final client = TmdbClient(apiKey: 'k', httpClient: recorder.client);

      expect(await client.downloadImage(null, basename: 'x'), isNull);
      expect(await client.downloadImage('', basename: 'x'), isNull);
      expect(recorder.requests, isEmpty);
    });
  });

  group('CatalogueImport.enrich', () {
    late Directory tmp;

    setUpAll(sqfliteFfiInit);

    setUp(() {
      databaseFactory = databaseFactoryFfi;
      tmp = Directory.systemTemp.createTempSync('mb_enrich_');
      MovieBoxDatabase.debugDatabasePath = '${tmp.path}/test.db';
    });

    tearDown(() async {
      await MovieBoxDatabase.instance.close();
      MovieBoxDatabase.debugDatabasePath = null;
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    TmdbClient clientReturning(Map<String, dynamic> result) => TmdbClient(
      apiKey: 'k',
      httpClient: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'results': [result],
          }),
          200,
        ),
      ),
    );

    test('fills the fields a folder scan leaves empty', () async {
      final title = MediaTitle(name: 'Amelie', sourcePath: '/a.mkv');
      final changed = await CatalogueImport.enrich(
        title,
        clientReturning({
          'id': 194,
          'title': 'Amelie',
          'release_date': '2001-04-25',
          'vote_average': 7.9,
          'overview': 'A shy waitress.',
          'genre_ids': [35, 10749],
        }),
      );

      expect(changed, isTrue);
      expect(title.year, 2001);
      expect(title.rating, 7.9);
      expect(title.synopsis, 'A shy waitress.');
      expect(title.genres, ['Comedy', 'Romance']);
    });

    test('never overwrites what the operator supplied', () async {
      // Someone who wrote their own synopsis into a manifest, or dropped a
      // poster next to the file, made a decision. TMDB fills gaps; it does not
      // get a vote on the parts that are already answered.
      final title = MediaTitle(
        name: 'Amelie',
        year: 2001,
        rating: 9.5,
        synopsis: 'Our own blurb.',
        genres: ['House pick'],
        sourcePath: '/a.mkv',
      );

      await CatalogueImport.enrich(
        title,
        clientReturning({
          'id': 194,
          'title': 'Amelie',
          'release_date': '1999-01-01',
          'vote_average': 7.9,
          'overview': 'A shy waitress.',
          'genre_ids': [35],
        }),
      );

      expect(title.year, 2001);
      expect(title.rating, 9.5);
      expect(title.synopsis, 'Our own blurb.');
      expect(title.genres, ['House pick']);
    });

    test('does nothing at all when no key is configured', () async {
      final title = MediaTitle(name: 'Amelie', sourcePath: '/a.mkv');
      expect(
        await CatalogueImport.enrich(title, TmdbClient(apiKey: '')),
        isFalse,
      );
      expect(title.year, isNull);
    });
  });

  group('schema migration', () {
    late Directory tmp;

    setUpAll(sqfliteFfiInit);

    setUp(() {
      databaseFactory = databaseFactoryFfi;
      tmp = Directory.systemTemp.createTempSync('mb_migrate_');
    });

    tearDown(() async {
      await MovieBoxDatabase.instance.close();
      MovieBoxDatabase.debugDatabasePath = null;
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test('upgrading a v1 install adds the cache and keeps the catalogue',
        () async {
      final path = '${tmp.path}/legacy.db';

      // A version-1 database as it shipped: titles, no tmdb_cache.
      final legacy = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (d, _) async {
            await d.execute('''
              CREATE TABLE titles(
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                kind TEXT NOT NULL DEFAULT 'movie',
                year INTEGER,
                rating REAL,
                synopsis TEXT NOT NULL DEFAULT '',
                genres TEXT NOT NULL DEFAULT '',
                poster_path TEXT,
                backdrop_path TEXT,
                duration_seconds INTEGER,
                source_path TEXT,
                source_uri TEXT,
                added_at TEXT NOT NULL)
            ''');
            await d.insert('titles', {
              'name': "The client's own film",
              'source_path': '/theirs.mkv',
              'added_at': DateTime.now().toIso8601String(),
            });
          },
        ),
      );
      await legacy.close();

      MovieBoxDatabase.debugDatabasePath = path;
      final db = MovieBoxDatabase.instance;

      // The catalogue is the client's data. An upgrade that drops and
      // recreates would be silent and unrecoverable, so this is the assertion
      // that matters most in the file.
      final titles = await db.titles();
      expect(titles.single.name, "The client's own film");

      await db.writeTmdbCache(key: 'k', payload: '{}');
      expect((await db.readTmdbCache('k'))!.payload, '{}');
      expect(await db.clearTmdbCache(), 1);
    });
  });
}

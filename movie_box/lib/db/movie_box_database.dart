import 'dart:io';

// Kept explicitly even though the analyzer sees sqflite_common_ffi as covering
// it. On Android and iOS this is the package that installs the plugin-backed
// default `databaseFactory`; sqflite_common_ffi only supplies the desktop one.
// Dropping it would analyze clean and then fail on a device.
// ignore: unnecessary_import
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../config/theye_storage.dart';
import '../models/models.dart';

/// Movie Box's SQLite database.
///
/// Follows the shape of the POS products' `PosDatabase` — private-constructor
/// singleton, a schema version with `_create`, foreign keys switched on — with
/// one deliberate difference: **the factory is chosen at runtime**.
///
/// The POS products call `databaseFactoryFfi` unconditionally, which is correct
/// for them because they only ship on Windows and Linux. `sqflite_common_ffi`
/// talks to a bundled SQLite through dart:ffi and there is no such library to
/// bind on Android or iOS; those platforms have SQLite in the OS and reach it
/// through the `sqflite` plugin instead. Getting this wrong does not fail at
/// compile time — it throws on first database access, on device only.
/// One cached lookup. A record rather than a model class — it never leaves the
/// database layer and the domain does not know it exists.
typedef TmdbCacheRow = ({int? tmdbId, String payload, String fetchedAt});

class MovieBoxDatabase {
  MovieBoxDatabase._();
  static final MovieBoxDatabase instance = MovieBoxDatabase._();

  Database? _db;

  /// Overrides where the database file lives.
  ///
  /// Exists for tests: [TheyeStorage] deliberately resolves to a real, stable,
  /// user-visible location, so without this every test run would share one
  /// database and accumulate each other's rows.
  static String? debugDatabasePath;

  /// Bumped whenever a table changes. Every bump needs a matching step in
  /// [_upgrade] *and* the same DDL in [_create] — an install that upgrades and
  /// a fresh install must end up with identical schemas.
  static const schemaVersion = 2;

  static bool get _usesFfi =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  /// Must run before the first database access on desktop. Safe to call more
  /// than once.
  static void initialiseFactory() {
    if (_usesFfi) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
  }

  Future<Database> get db async {
    final existing = _db;
    if (existing != null) return existing;

    initialiseFactory();
    return _db = await databaseFactory.openDatabase(
      debugDatabasePath ?? await TheyeStorage.databaseFile('movie_box.db'),
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onCreate: _create,
        onUpgrade: _upgrade,
        onOpen: (d) => d.execute('PRAGMA foreign_keys = ON'),
      ),
    );
  }

  Future<void> _create(Database d, int version) async {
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

    await d.execute('''
      CREATE TABLE seasons(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title_id INTEGER NOT NULL REFERENCES titles(id) ON DELETE CASCADE,
        number INTEGER NOT NULL,
        name TEXT NOT NULL DEFAULT '',
        UNIQUE(title_id, number))
    ''');

    await d.execute('''
      CREATE TABLE episodes(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        season_id INTEGER NOT NULL REFERENCES seasons(id) ON DELETE CASCADE,
        number INTEGER NOT NULL,
        name TEXT NOT NULL,
        synopsis TEXT NOT NULL DEFAULT '',
        duration_seconds INTEGER,
        source_path TEXT,
        source_uri TEXT,
        still_path TEXT,
        UNIQUE(season_id, number))
    ''');

    await d.execute('''
      CREATE TABLE categories(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        sort_order INTEGER NOT NULL DEFAULT 0)
    ''');

    await d.execute('''
      CREATE TABLE title_categories(
        title_id INTEGER NOT NULL REFERENCES titles(id) ON DELETE CASCADE,
        category_id INTEGER NOT NULL REFERENCES categories(id) ON DELETE CASCADE,
        PRIMARY KEY(title_id, category_id))
    ''');

    // One row per title-or-episode. The unique index is what makes "resume
    // where I left off" idempotent: writing progress upserts rather than
    // accumulating a row per pause.
    await d.execute('''
      CREATE TABLE watch_progress(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        title_id INTEGER NOT NULL REFERENCES titles(id) ON DELETE CASCADE,
        episode_id INTEGER REFERENCES episodes(id) ON DELETE CASCADE,
        position_seconds INTEGER NOT NULL DEFAULT 0,
        duration_seconds INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL)
    ''');
    // COALESCE because SQLite treats every NULL as distinct, so a plain
    // UNIQUE(title_id, episode_id) would happily allow many movie rows.
    await d.execute('''
      CREATE UNIQUE INDEX idx_watch_progress_unique
        ON watch_progress(title_id, COALESCE(episode_id, -1))
    ''');

    await d.execute('''
      CREATE TABLE my_list(
        title_id INTEGER PRIMARY KEY REFERENCES titles(id) ON DELETE CASCADE,
        added_at TEXT NOT NULL)
    ''');

    await d.execute('''
      CREATE TABLE profiles(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        is_kids INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL)
    ''');

    await d.execute('''
      CREATE TABLE settings(
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL)
    ''');

    await _createTmdbCache(d);

    await d.execute('CREATE INDEX idx_titles_kind ON titles(kind)');
    await d.execute('CREATE INDEX idx_episodes_season ON episodes(season_id)');

    // The nav rail's sections. Operator-editable afterwards — these are a
    // starting point, not a fixed taxonomy.
    final now = DateTime.now().toIso8601String();
    const seedCategories = ['Movies', 'TV Series', 'Anime', 'Kids', 'Short'];
    for (var i = 0; i < seedCategories.length; i++) {
      await d.insert('categories', {
        'name': seedCategories[i],
        'sort_order': i,
      });
    }
    await d.insert('profiles', {
      'name': 'Default',
      'is_kids': 0,
      'created_at': now,
    });
  }

  /// v1 -> v2: the TMDB lookup cache.
  ///
  /// Written as a ladder of `if`s rather than a switch so a machine two
  /// versions behind walks every step in order. Existing installs have real
  /// catalogues in them; this must never be a drop-and-recreate.
  Future<void> _upgrade(Database d, int from, int to) async {
    if (from < 2) await _createTmdbCache(d);
  }

  /// Metadata lookups, keyed by the query rather than by TMDB id.
  ///
  /// Keyed that way because the expensive thing to avoid repeating is the
  /// *search* — including the searches that found nothing, which are cached as
  /// an empty payload. Rescanning a library of family videos TMDB has never
  /// heard of should cost no requests the second time.
  static Future<void> _createTmdbCache(Database d) => d.execute('''
      CREATE TABLE tmdb_cache(
        query_key TEXT PRIMARY KEY,
        tmdb_id INTEGER,
        payload TEXT NOT NULL,
        fetched_at TEXT NOT NULL)
    ''');

  // ------------------------------------------------------------ tmdb cache

  Future<TmdbCacheRow?> readTmdbCache(String key) async {
    final rows = await (await db).query(
      'tmdb_cache',
      where: 'query_key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return (
      tmdbId: rows.first['tmdb_id'] as int?,
      payload: rows.first['payload'] as String,
      fetchedAt: rows.first['fetched_at'] as String,
    );
  }

  Future<void> writeTmdbCache({
    required String key,
    required String payload,
    int? tmdbId,
  }) async {
    await (await db).insert('tmdb_cache', {
      'query_key': key,
      'tmdb_id': tmdbId,
      'payload': payload,
      'fetched_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Settings offers this so an operator who has fixed a bad key, or whose
  /// artwork came back wrong, can force the next scan to ask again.
  Future<int> clearTmdbCache() async => (await db).delete('tmdb_cache');

  // ---------------------------------------------------------------- titles

  Future<List<MediaTitle>> titles({TitleKind? kind, int? limit}) async {
    final rows = await (await db).query(
      'titles',
      where: kind == null ? null : 'kind = ?',
      whereArgs: kind == null ? null : [kind.name],
      orderBy: 'added_at DESC',
      limit: limit,
    );
    return rows.map(MediaTitle.fromRow).toList();
  }

  Future<MediaTitle?> titleById(int id) async {
    final rows = await (await db).query(
      'titles',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : MediaTitle.fromRow(rows.first);
  }

  Future<List<MediaTitle>> search(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final rows = await (await db).query(
      'titles',
      where: 'name LIKE ?',
      whereArgs: ['%$q%'],
      orderBy: 'name',
      limit: 100,
    );
    return rows.map(MediaTitle.fromRow).toList();
  }

  Future<int> upsertTitle(MediaTitle t) async {
    final invalid = t.validate();
    if (invalid != null) throw ArgumentError(invalid);
    final d = await db;
    if (t.id == null) return t.id = await d.insert('titles', t.toRow());
    await d.update('titles', t.toRow(), where: 'id = ?', whereArgs: [t.id]);
    return t.id!;
  }

  Future<List<MediaTitle>> titlesInCategory(int categoryId) async {
    final rows = await (await db).rawQuery(
      '''SELECT t.* FROM titles t
         JOIN title_categories tc ON tc.title_id = t.id
         WHERE tc.category_id = ?
         ORDER BY t.added_at DESC''',
      [categoryId],
    );
    return rows.map(MediaTitle.fromRow).toList();
  }

  Future<void> assignCategory(int titleId, int categoryId) async {
    await (await db).insert('title_categories', {
      'title_id': titleId,
      'category_id': categoryId,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  // ------------------------------------------------------------ categories

  Future<List<Category>> categories() async {
    final rows = await (await db).query('categories', orderBy: 'sort_order');
    return rows.map(Category.fromRow).toList();
  }

  // ----------------------------------------------------- seasons/episodes

  Future<List<Season>> seasonsOf(int titleId) async {
    final rows = await (await db).query(
      'seasons',
      where: 'title_id = ?',
      whereArgs: [titleId],
      orderBy: 'number',
    );
    return rows.map(Season.fromRow).toList();
  }

  Future<List<Episode>> episodesOf(int seasonId) async {
    final rows = await (await db).query(
      'episodes',
      where: 'season_id = ?',
      whereArgs: [seasonId],
      orderBy: 'number',
    );
    return rows.map(Episode.fromRow).toList();
  }

  Future<Episode?> episodeById(int id) async {
    final rows = await (await db).query(
      'episodes',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : Episode.fromRow(rows.first);
  }

  // -------------------------------------------------------------- progress

  /// Upserts by (title, episode) so pausing repeatedly updates one row.
  Future<void> saveProgress(WatchProgress p) async {
    await (await db).insert(
      'watch_progress',
      p.toRow()..remove('id'),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<WatchProgress?> progressFor(int titleId, {int? episodeId}) async {
    final rows = await (await db).query(
      'watch_progress',
      where: 'title_id = ? AND COALESCE(episode_id, -1) = ?',
      whereArgs: [titleId, episodeId ?? -1],
      limit: 1,
    );
    return rows.isEmpty ? null : WatchProgress.fromRow(rows.first);
  }

  /// The Continue Watching rail. Anything past [finishedAtPercent] is dropped:
  /// a title sitting at "99% watched" forever is noise, not a shortcut.
  Future<List<ResumeEntry>> continueWatching({
    int finishedAtPercent = 95,
    int limit = 20,
  }) async {
    final rows = await (await db).rawQuery(
      '''SELECT wp.*, t.id AS t_id FROM watch_progress wp
         JOIN titles t ON t.id = wp.title_id
         ORDER BY wp.updated_at DESC
         LIMIT ?''',
      [limit * 2],
    );

    final out = <ResumeEntry>[];
    for (final row in rows) {
      final progress = WatchProgress.fromRow(row);
      if (progress.percent >= finishedAtPercent) continue;
      if (progress.percent <= 0) continue;
      final title = await titleById(progress.titleId);
      if (title == null) continue;
      final episode = progress.episodeId == null
          ? null
          : await episodeById(progress.episodeId!);
      out.add(ResumeEntry(title: title, progress: progress, episode: episode));
      if (out.length >= limit) break;
    }
    return out;
  }

  // --------------------------------------------------------------- my list

  Future<List<MediaTitle>> myList() async {
    final rows = await (await db).rawQuery('''SELECT t.* FROM titles t
         JOIN my_list m ON m.title_id = t.id
         ORDER BY m.added_at DESC''');
    return rows.map(MediaTitle.fromRow).toList();
  }

  Future<bool> isInMyList(int titleId) async {
    final rows = await (await db).query(
      'my_list',
      where: 'title_id = ?',
      whereArgs: [titleId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<void> toggleMyList(int titleId) async {
    final d = await db;
    if (await isInMyList(titleId)) {
      await d.delete('my_list', where: 'title_id = ?', whereArgs: [titleId]);
    } else {
      await d.insert('my_list', {
        'title_id': titleId,
        'added_at': DateTime.now().toIso8601String(),
      });
    }
  }

  /// Test hook: drop the handle so the next access reopens.
  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../config/movie_box_config.dart';
import '../db/movie_box_database.dart';
import '../models/models.dart';
import 'tmdb_client.dart';

/// Gets the operator's library into the database.
///
/// Two routes, both entirely operator-controlled, and nothing else. Movie Box
/// bundles no catalogue and scrapes no third-party source: it indexes what the
/// operator points it at, which is theirs to point at. This mirrors how every
/// other THEYE product is filled — the client supplies their own data on first
/// run, and the repo ships none of it.
class CatalogueImport {
  CatalogueImport._();

  /// Extensions treated as playable. Deliberately conservative — anything not
  /// listed is skipped rather than added as an entry that fails at play time.
  static const _videoExtensions = {
    '.mp4',
    '.m4v',
    '.mkv',
    '.mov',
    '.avi',
    '.webm',
    '.mpg',
    '.mpeg',
    '.wmv',
  };

  static const _imageExtensions = ['.jpg', '.jpeg', '.png', '.webp'];

  /// Finds artwork the operator already has sitting next to their media.
  ///
  /// Nothing is downloaded and nothing is bundled — this only looks for files
  /// already on their disk, which keeps the white-label rule intact. Without it
  /// a folder scan sets no poster at all and every card falls back to title
  /// text, which is not what the product is supposed to look like.
  ///
  /// Checked in the order people actually organise libraries:
  ///
  ///   1. `The Last House.jpg`       — beside the video, same basename
  ///   2. `poster.jpg`               — one film per folder
  ///   3. `posters/The Last House.jpg`
  ///
  /// [suffix] picks the backdrop variants instead (`<name>-backdrop.jpg`,
  /// `backdrop.jpg`).
  static String? findArtwork(String videoPath, {String suffix = ''}) {
    final dir = p.dirname(videoPath);
    final base = p.basenameWithoutExtension(videoPath);
    final bare = suffix.isEmpty ? 'poster' : suffix;

    for (final ext in _imageExtensions) {
      final candidates = [
        p.join(dir, '$base$suffix$ext'),
        p.join(dir, '$bare$ext'),
        p.join(dir, suffix.isEmpty ? 'posters' : 'backdrops', '$base$ext'),
      ];
      for (final c in candidates) {
        if (File(c).existsSync()) return c;
      }
    }
    return null;
  }

  /// Result of a scan, so the UI can say what happened rather than just
  /// finishing silently.
  static Future<ImportResult> run() async {
    final profile = MovieBoxConfig.instance.profile;
    final target = profile.cataloguePath.trim();
    if (target.isEmpty) {
      return ImportResult(error: 'No catalogue location set.');
    }
    return switch (profile.catalogueSource) {
      CatalogueSource.folderScan => _scanFolder(target),
      CatalogueSource.manifest => _readManifest(target),
    };
  }

  static Future<ImportResult> _scanFolder(String path) async {
    final dir = Directory(path);
    if (!await dir.exists()) {
      return ImportResult(error: 'Folder not found: $path');
    }

    final db = MovieBoxDatabase.instance;
    final categories = await db.categories();

    final tmdb = TmdbClient(apiKey: MovieBoxConfig.instance.profile.tmdbApiKey);

    var added = 0;
    var skipped = 0;
    var enriched = 0;

    try {
      await for (final entity in dir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        if (!_videoExtensions.contains(
          p.extension(entity.path).toLowerCase(),
        )) {
          skipped++;
          continue;
        }
        final title = MediaTitle(
          name: _nameFromFilename(entity.path),
          year: _yearFromFilename(entity.path),
          posterPath: findArtwork(entity.path),
          backdropPath: findArtwork(entity.path, suffix: '-backdrop'),
          sourcePath: entity.path,
        );
        if (await enrich(title, tmdb)) enriched++;
        try {
          final id = await db.upsertTitle(title);
          await _assignCategories(db, id, title, categories);
          added++;
        } on ArgumentError {
          skipped++;
        }
      }
    } finally {
      tmdb.close();
    }

    return ImportResult(added: added, skipped: skipped, enriched: enriched);
  }

  /// Puts a title on its shelves: its primary one (Movies or TV Series, by
  /// [MediaTitle.kind]) plus Anime or Kids when TMDB's own genres say so.
  ///
  /// These are overlays, not a replacement -- a Studio Ghibli film sits in
  /// both Movies and Anime, the way an operator's own eye would file it.
  /// Short has no TMDB signal to key off (genre and runtime don't say a
  /// video is a "short"), so it stays a manual shelf for now.
  static Future<void> _assignCategories(
    MovieBoxDatabase db,
    int titleId,
    MediaTitle title,
    List<Category> categories,
  ) async {
    Category? byName(String name) =>
        categories.where((c) => c.name == name).firstOrNull;

    final primary = byName(title.isSeries ? 'TV Series' : 'Movies');
    if (primary != null) await db.assignCategory(titleId, primary.id!);

    if (title.genres.contains('Animation')) {
      final anime = byName('Anime');
      if (anime != null) await db.assignCategory(titleId, anime.id!);
    }
    if (title.genres.contains('Family')) {
      final kids = byName('Kids');
      if (kids != null) await db.assignCategory(titleId, kids.id!);
    }
  }

  /// Fills the gaps in [title] from TMDB, in place. Returns whether anything
  /// was filled.
  ///
  /// **Local data always wins.** If the operator put a poster next to the file
  /// or wrote a synopsis into their manifest, that is a deliberate choice and
  /// TMDB does not overwrite it — this only fills fields that are still empty.
  /// A folder scan leaves almost all of them empty, which is exactly the case
  /// this exists for: without it, a scanned library is grey cards with
  /// filenames on them.
  ///
  /// Silent when TMDB is not configured or not reachable, by design. A venue
  /// whose connection is down still gets its scan, just without artwork.
  static Future<bool> enrich(MediaTitle title, TmdbClient tmdb) async {
    if (!tmdb.enabled) return false;
    var match = await tmdb.search(
      title.name,
      year: title.year,
      series: title.isSeries,
    );

    // A folder scan never marks anything as a series up front -- there is no
    // season/episode structure to read yet, so every title starts out a
    // plain movie. Before giving up, try the TV side of TMDB too: a real
    // series in the library should land on its own shelf rather than
    // silently sitting in Movies for want of a second guess.
    if (match == null && !title.isSeries) {
      match = await tmdb.search(title.name, year: title.year, series: true);
      if (match != null) title.kind = TitleKind.series;
    }
    if (match == null) return false;

    var changed = false;
    if (title.year == null && match.year != null) {
      title.year = match.year;
      changed = true;
    }
    if (title.rating == null && match.rating != null) {
      title.rating = match.rating;
      changed = true;
    }
    if (title.synopsis.trim().isEmpty && match.synopsis.isNotEmpty) {
      title.synopsis = match.synopsis;
      changed = true;
    }
    if (title.genres.isEmpty && match.genres.isNotEmpty) {
      title.genres = match.genres;
      changed = true;
    }
    if (title.posterPath == null) {
      final path = await tmdb.downloadImage(
        match.posterUrlPath,
        basename: 'tmdb_${match.tmdbId}_poster',
      );
      if (path != null) {
        title.posterPath = path;
        changed = true;
      }
    }
    if (title.backdropPath == null) {
      final path = await tmdb.downloadImage(
        match.backdropUrlPath,
        basename: 'tmdb_${match.tmdbId}_backdrop',
        size: 'w1280',
      );
      if (path != null) {
        title.backdropPath = path;
        changed = true;
      }
    }
    return changed;
  }

  static Future<ImportResult> _readManifest(String pathOrUri) async {
    final file = File(pathOrUri);
    if (!await file.exists()) {
      return ImportResult(error: 'Manifest not found: $pathOrUri');
    }

    late final List<dynamic> entries;
    try {
      final decoded = jsonDecode(await file.readAsString());
      entries = decoded is List
          ? decoded
          : (decoded as Map<String, dynamic>)['titles'] as List<dynamic>;
    } catch (e) {
      return ImportResult(error: 'Manifest is not valid JSON: $e');
    }

    final db = MovieBoxDatabase.instance;
    final categories = await db.categories();
    final tmdb = TmdbClient(apiKey: MovieBoxConfig.instance.profile.tmdbApiKey);
    var added = 0;
    var skipped = 0;
    var enriched = 0;

    for (final raw in entries) {
      if (raw is! Map<String, dynamic>) {
        skipped++;
        continue;
      }
      final title = MediaTitle(
        name: (raw['name'] ?? '') as String,
        year: raw['year'] as int?,
        rating: (raw['rating'] as num?)?.toDouble(),
        synopsis: (raw['synopsis'] ?? '') as String,
        genres: ((raw['genres'] as List<dynamic>?) ?? const [])
            .map((g) => g.toString())
            .toList(),
        posterPath: raw['poster'] as String?,
        backdropPath: raw['backdrop'] as String?,
        sourcePath: raw['path'] as String?,
        sourceUri: raw['uri'] as String?,
        // The manifest is the operator's own word on what a title is --
        // trusted outright, the same way its poster or synopsis is, rather
        // than left for TMDB to guess at.
        kind: raw['kind'] == 'series' ? TitleKind.series : TitleKind.movie,
      );
      if (await enrich(title, tmdb)) enriched++;
      try {
        final id = await db.upsertTitle(title);
        await _assignCategories(db, id, title, categories);
        added++;
      } on ArgumentError {
        // A malformed entry should not abort the whole import — count it and
        // carry on, so one bad line in a thousand-title manifest is a warning
        // rather than a failed scan.
        skipped++;
      }
    }

    tmdb.close();
    return ImportResult(added: added, skipped: skipped, enriched: enriched);
  }

  /// "The.Last.House.2026.1080p.mkv" -> "The Last House".
  static String _nameFromFilename(String path) {
    var name = p.basenameWithoutExtension(path);
    name = name.replaceAll(RegExp(r'[._]+'), ' ');
    // Cut at the first release-metadata marker; everything after it is noise.
    final cut = RegExp(
      r'\b(19|20)\d{2}\b|\b(1080p|720p|2160p|4k|bluray|webrip|hdtv|x264|x265)\b',
      caseSensitive: false,
    ).firstMatch(name);
    if (cut != null && cut.start > 0) name = name.substring(0, cut.start);
    return name.trim().isEmpty ? p.basenameWithoutExtension(path) : name.trim();
  }

  /// Test seams. The parsing rules are the fiddly part of a folder scan and
  /// deserve direct coverage; the scan itself needs a filesystem.
  static String debugNameFromFilename(String path) => _nameFromFilename(path);
  static int? debugYearFromFilename(String path) => _yearFromFilename(path);

  static int? _yearFromFilename(String path) {
    final m = RegExp(r'\b((19|20)\d{2})\b').firstMatch(path);
    final year = m == null ? null : int.tryParse(m.group(1)!);
    if (year == null) return null;
    return (year >= 1880 && year <= DateTime.now().year + 5) ? year : null;
  }
}

class ImportResult {
  ImportResult({
    this.added = 0,
    this.skipped = 0,
    this.enriched = 0,
    this.error,
  });

  final int added;
  final int skipped;

  /// How many entries TMDB filled in. Reported separately because zero here
  /// with a healthy [added] is the signal that the key is missing or wrong —
  /// otherwise a silent degrade looks identical to a working scan.
  final int enriched;

  final String? error;

  bool get ok => error == null;

  String get summary =>
      error ??
      'Added $added, skipped $skipped'
          '${enriched > 0 ? ', $enriched enriched from TMDB' : ''}.';
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}

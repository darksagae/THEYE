/// Every Movie Box model, in one file — matching the convention the other
/// THEYE products use (`lib/models/models.dart`).
///
/// Conventions carried over so the codebases read the same way: hand-written
/// `toRow`/`fromRow` against snake_case columns, dates as ISO-8601 TEXT, and a
/// `validate()` returning a human-readable error string or null.
library;

enum TitleKind { movie, series }

/// One catalogue entry: a film, or a series that owns seasons and episodes.
class MediaTitle {
  MediaTitle({
    this.id,
    required this.name,
    this.kind = TitleKind.movie,
    this.year,
    this.rating,
    this.synopsis = '',
    this.genres = const [],
    this.posterPath,
    this.backdropPath,
    this.durationSeconds,
    this.sourcePath,
    this.sourceUri,
    this.addedAt,
  });

  int? id;
  String name;
  TitleKind kind;
  int? year;

  /// Operator-supplied score, 0.0–10.0. Shown in the hero banner.
  double? rating;

  String synopsis;
  List<String> genres;

  String? posterPath;
  String? backdropPath;

  /// Runtime for a movie. Null for a series — its episodes carry their own.
  int? durationSeconds;

  /// Where the media actually is. Both are nullable and both are kept:
  /// [sourcePath] for a local file, [sourceUri] for something the operator
  /// hosts. Carrying both means adding a remote catalogue later is a code
  /// change, not a schema migration.
  String? sourcePath;
  String? sourceUri;

  DateTime? addedAt;

  bool get isSeries => kind == TitleKind.series;

  /// True when this entry actually points at something playable.
  bool get isPlayable =>
      (sourcePath != null && sourcePath!.isNotEmpty) ||
      (sourceUri != null && sourceUri!.isNotEmpty);

  String? validate() {
    if (name.trim().isEmpty) return 'Title needs a name';
    if (year != null && (year! < 1880 || year! > 2200)) {
      return 'Year $year is not a plausible release year';
    }
    if (rating != null && (rating! < 0 || rating! > 10)) {
      return 'Rating must be between 0 and 10';
    }
    // A movie with no source is an empty shelf entry. A series is allowed one,
    // because its episodes hold the sources.
    if (!isSeries && !isPlayable) return 'Movie has no media source';
    return null;
  }

  Map<String, dynamic> toRow() => {
    if (id != null) 'id': id,
    'name': name.trim(),
    'kind': kind.name,
    'year': year,
    'rating': rating,
    'synopsis': synopsis,
    'genres': genres.join(','),
    'poster_path': posterPath,
    'backdrop_path': backdropPath,
    'duration_seconds': durationSeconds,
    'source_path': sourcePath,
    'source_uri': sourceUri,
    'added_at': (addedAt ?? DateTime.now()).toIso8601String(),
  };

  factory MediaTitle.fromRow(Map<String, dynamic> r) => MediaTitle(
    id: r['id'] as int?,
    name: r['name'] as String,
    kind: TitleKind.values.firstWhere(
      (e) => e.name == r['kind'],
      orElse: () => TitleKind.movie,
    ),
    year: r['year'] as int?,
    rating: (r['rating'] as num?)?.toDouble(),
    synopsis: (r['synopsis'] ?? '') as String,
    genres: ((r['genres'] ?? '') as String)
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList(),
    posterPath: r['poster_path'] as String?,
    backdropPath: r['backdrop_path'] as String?,
    durationSeconds: r['duration_seconds'] as int?,
    sourcePath: r['source_path'] as String?,
    sourceUri: r['source_uri'] as String?,
    addedAt: DateTime.tryParse((r['added_at'] ?? '') as String),
  );
}

class Season {
  Season({this.id, required this.titleId, required this.number, this.name = ''});

  int? id;
  int titleId;
  int number;
  String name;

  Map<String, dynamic> toRow() => {
    if (id != null) 'id': id,
    'title_id': titleId,
    'number': number,
    'name': name,
  };

  factory Season.fromRow(Map<String, dynamic> r) => Season(
    id: r['id'] as int?,
    titleId: r['title_id'] as int,
    number: r['number'] as int,
    name: (r['name'] ?? '') as String,
  );
}

class Episode {
  Episode({
    this.id,
    required this.seasonId,
    required this.number,
    required this.name,
    this.synopsis = '',
    this.durationSeconds,
    this.sourcePath,
    this.sourceUri,
    this.stillPath,
  });

  int? id;
  int seasonId;
  int number;
  String name;
  String synopsis;
  int? durationSeconds;
  String? sourcePath;
  String? sourceUri;
  String? stillPath;

  bool get isPlayable =>
      (sourcePath != null && sourcePath!.isNotEmpty) ||
      (sourceUri != null && sourceUri!.isNotEmpty);

  String? validate() {
    if (name.trim().isEmpty) return 'Episode needs a name';
    if (!isPlayable) return 'Episode has no media source';
    return null;
  }

  Map<String, dynamic> toRow() => {
    if (id != null) 'id': id,
    'season_id': seasonId,
    'number': number,
    'name': name.trim(),
    'synopsis': synopsis,
    'duration_seconds': durationSeconds,
    'source_path': sourcePath,
    'source_uri': sourceUri,
    'still_path': stillPath,
  };

  factory Episode.fromRow(Map<String, dynamic> r) => Episode(
    id: r['id'] as int?,
    seasonId: r['season_id'] as int,
    number: r['number'] as int,
    name: r['name'] as String,
    synopsis: (r['synopsis'] ?? '') as String,
    durationSeconds: r['duration_seconds'] as int?,
    sourcePath: r['source_path'] as String?,
    sourceUri: r['source_uri'] as String?,
    stillPath: r['still_path'] as String?,
  );
}

/// A browsable section — Movies, TV Series, Anime, Kids, Short. Operator
/// defined, because "Anime" is not a universal category and a corporate
/// training library wants entirely different ones.
class Category {
  Category({this.id, required this.name, this.sortOrder = 0});

  int? id;
  String name;
  int sortOrder;

  Map<String, dynamic> toRow() => {
    if (id != null) 'id': id,
    'name': name.trim(),
    'sort_order': sortOrder,
  };

  factory Category.fromRow(Map<String, dynamic> r) => Category(
    id: r['id'] as int?,
    name: r['name'] as String,
    sortOrder: (r['sort_order'] ?? 0) as int,
  );
}

/// How far through something the viewer got. Drives the Continue Watching rail
/// and the resume position.
class WatchProgress {
  WatchProgress({
    this.id,
    required this.titleId,
    this.episodeId,
    required this.positionSeconds,
    required this.durationSeconds,
    this.updatedAt,
  });

  int? id;
  int titleId;

  /// Null for a movie; set for an episode of a series.
  int? episodeId;

  int positionSeconds;
  int durationSeconds;
  DateTime? updatedAt;

  /// 0–100, clamped. Guards against a zero duration, which would otherwise
  /// divide by zero the first time a stream reports its length late.
  int get percent {
    if (durationSeconds <= 0) return 0;
    final pct = (positionSeconds / durationSeconds * 100).round();
    return pct.clamp(0, 100);
  }

  Map<String, dynamic> toRow() => {
    if (id != null) 'id': id,
    'title_id': titleId,
    'episode_id': episodeId,
    'position_seconds': positionSeconds,
    'duration_seconds': durationSeconds,
    'updated_at': (updatedAt ?? DateTime.now()).toIso8601String(),
  };

  factory WatchProgress.fromRow(Map<String, dynamic> r) => WatchProgress(
    id: r['id'] as int?,
    titleId: r['title_id'] as int,
    episodeId: r['episode_id'] as int?,
    positionSeconds: (r['position_seconds'] ?? 0) as int,
    durationSeconds: (r['duration_seconds'] ?? 0) as int,
    updatedAt: DateTime.tryParse((r['updated_at'] ?? '') as String),
  );
}

/// A title on the Continue Watching rail: the entry plus where it was left.
class ResumeEntry {
  ResumeEntry({required this.title, required this.progress, this.episode});

  final MediaTitle title;
  final WatchProgress progress;
  final Episode? episode;

  String get label => episode == null
      ? title.name
      : '${title.name} — S${episode!.seasonId} E${episode!.number}';
}

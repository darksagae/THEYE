import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../config/theye_storage.dart';
import '../db/movie_box_database.dart';
import '../models/models.dart';

/// What a lookup came back with. Every field is optional because a match may
/// be partial and a partial match is still worth keeping — a poster with no
/// synopsis beats a grey card.
class TmdbMatch {
  const TmdbMatch({
    required this.tmdbId,
    required this.name,
    this.year,
    this.rating,
    this.synopsis = '',
    this.genres = const [],
    this.posterUrlPath,
    this.backdropUrlPath,
  });

  final int tmdbId;
  final String name;
  final int? year;
  final double? rating;
  final String synopsis;
  final List<String> genres;

  /// TMDB's own relative path, e.g. `/qJ2tW6WMUDux911r6m7haRef0WH.jpg`. Not a
  /// URL — the size segment is chosen at download time.
  final String? posterUrlPath;
  final String? backdropUrlPath;

  /// A browsable URL for the poster. Used by the discover screen, which shows
  /// titles the operator does not own — nothing is downloaded for those until
  /// they actually have the film.
  String? get posterUrl => posterUrlPath == null
      ? null
      : '${TmdbClient._imageHost}/w500$posterUrlPath';

  /// A throwaway [MediaTitle] for rendering in a rail. Never saved: it has no
  /// source, so [MediaTitle.validate] would rightly reject it.
  MediaTitle toDisplayTitle() => MediaTitle(
    name: name,
    year: year,
    rating: rating,
    synopsis: synopsis,
    genres: genres,
    posterPath: posterUrl,
  );

  Map<String, dynamic> toJson() => {
    'tmdbId': tmdbId,
    'name': name,
    'year': year,
    'rating': rating,
    'synopsis': synopsis,
    'genres': genres,
    'posterUrlPath': posterUrlPath,
    'backdropUrlPath': backdropUrlPath,
  };

  factory TmdbMatch.fromJson(Map<String, dynamic> j) => TmdbMatch(
    tmdbId: j['tmdbId'] as int,
    name: (j['name'] ?? '') as String,
    year: j['year'] as int?,
    rating: (j['rating'] as num?)?.toDouble(),
    synopsis: (j['synopsis'] ?? '') as String,
    genres: ((j['genres'] as List<dynamic>?) ?? const [])
        .map((g) => g.toString())
        .toList(),
    posterUrlPath: j['posterUrlPath'] as String?,
    backdropUrlPath: j['backdropUrlPath'] as String?,
  );

  /// Parses one entry from `/search/*`, `/trending/*` or `/discover/*`. All
  /// three return the same shape; only the title field's name differs between
  /// movies (`title`) and series (`name`).
  static TmdbMatch? fromApi(Map<String, dynamic> j) {
    final id = j['id'];
    if (id is! int) return null;
    final name = (j['title'] ?? j['name'] ?? '') as String;
    if (name.trim().isEmpty) return null;
    final date = (j['release_date'] ?? j['first_air_date'] ?? '') as String;
    return TmdbMatch(
      tmdbId: id,
      name: name,
      year: date.length >= 4 ? int.tryParse(date.substring(0, 4)) : null,
      rating: (j['vote_average'] as num?)?.toDouble(),
      synopsis: (j['overview'] ?? '') as String,
      genres: _genreNames(j),
      posterUrlPath: j['poster_path'] as String?,
      backdropUrlPath: j['backdrop_path'] as String?,
    );
  }

  /// Search results carry `genre_ids`; a details fetch carries `genres` as
  /// objects. Handle both so one parser serves every endpoint.
  static List<String> _genreNames(Map<String, dynamic> j) {
    final objects = j['genres'];
    if (objects is List) {
      return objects
          .whereType<Map<String, dynamic>>()
          .map((g) => (g['name'] ?? '').toString())
          .where((n) => n.isNotEmpty)
          .toList();
    }
    final ids = j['genre_ids'];
    if (ids is List) {
      return ids
          .whereType<int>()
          .map((id) => TmdbClient.genreNames[id])
          .whereType<String>()
          .toList();
    }
    return const [];
  }
}

/// Metadata and artwork from The Movie Database.
///
/// **Metadata only.** TMDB indexes films; it does not stream them, and neither
/// does this client. What it supplies is what a catalogue shell is otherwise
/// missing: posters, backdrops, ratings, years, genres and synopses for media
/// the operator already holds. Nothing here fetches or plays a film.
///
/// Three rules the rest of the app depends on:
///
///  * **No key is bundled.** [apiKey] comes from the operator's profile. A key
///    shipped in an APK is extractable in about a minute and shared by every
///    install, so one heavy client gets it revoked for all of them.
///  * **Everything degrades to null.** No key, no network, a timeout, a rate
///    limit or simply no match all return null or an empty list. A scan that
///    cannot reach TMDB is a scan without artwork, never a failed scan.
///  * **Results are cached in SQLite**, including misses, so a rescan of a
///    thousand-file library does not re-issue a thousand requests, and so the
///    app still shows what it found when the connection is gone.
class TmdbClient {
  TmdbClient({required this.apiKey, http.Client? httpClient, this.cache = true})
    : _http = httpClient ?? http.Client();

  final String apiKey;
  final http.Client _http;

  /// Off in tests that want to assert on request counts.
  final bool cache;

  static const _host = 'api.themoviedb.org';
  static const _imageHost = 'https://image.tmdb.org/t/p';
  static const _timeout = Duration(seconds: 12);

  /// How long a cached lookup is trusted. Long, because film metadata barely
  /// changes and the offline case matters more than freshness here.
  static const cacheTtl = Duration(days: 30);

  bool get enabled => apiKey.trim().isNotEmpty;

  /// TMDB's movie genre ids. Hardcoded rather than fetched: the list has been
  /// stable for years, and one fewer request per scan is worth more than
  /// tracking an occasional addition. An unknown id is simply dropped.
  static const genreNames = <int, String>{
    28: 'Action',
    12: 'Adventure',
    16: 'Animation',
    35: 'Comedy',
    80: 'Crime',
    99: 'Documentary',
    18: 'Drama',
    10751: 'Family',
    14: 'Fantasy',
    36: 'History',
    27: 'Horror',
    10402: 'Music',
    9648: 'Mystery',
    10749: 'Romance',
    878: 'Science Fiction',
    10770: 'TV Movie',
    53: 'Thriller',
    10752: 'War',
    37: 'Western',
    10759: 'Action & Adventure',
    10762: 'Kids',
    10763: 'News',
    10764: 'Reality',
    10765: 'Sci-Fi & Fantasy',
    10766: 'Soap',
    10767: 'Talk',
    10768: 'War & Politics',
  };

  /// Best match for a title, or null.
  ///
  /// [year] narrows the search when the filename carried one — "The Thing"
  /// without a year is three different films.
  Future<TmdbMatch?> search(
    String name, {
    int? year,
    bool series = false,
  }) async {
    if (!enabled) return null;
    final query = name.trim();
    if (query.isEmpty) return null;

    final key =
        'search:${series ? 'tv' : 'movie'}:'
        '${query.toLowerCase()}:${year ?? ''}';
    final cached = await _readCache(key);
    if (cached != null) return cached.match;

    final body = await _get(series ? 'search/tv' : 'search/movie', {
      'query': query,
      if (year != null) (series ? 'first_air_date_year' : 'year'): '$year',
    });

    TmdbMatch? match;
    if (body != null) {
      final results = body['results'];
      if (results is List && results.isNotEmpty) {
        match = TmdbMatch.fromApi(results.first as Map<String, dynamic>);
      }
    }

    // A miss is cached too. Rescanning a library of holiday videos that TMDB
    // has never heard of should not re-ask every time.
    if (body != null) await _writeCache(key, match);
    return match;
  }

  /// What is popular right now — the "New & Trending" rail.
  ///
  /// Listing only. These are not playable unless the operator happens to hold
  /// the title, which is exactly why the discover screen labels them.
  Future<List<TmdbMatch>> trending({bool series = false}) async {
    if (!enabled) return const [];

    final key = 'trending:${series ? 'tv' : 'movie'}';
    final cached = await _readCache(key, ttl: const Duration(hours: 12));
    if (cached != null) return cached.list;

    final body = await _get('trending/${series ? 'tv' : 'movie'}/week', {});
    if (body == null) return const [];

    final results = body['results'];
    final out = results is List
        ? results
              .whereType<Map<String, dynamic>>()
              .map(TmdbMatch.fromApi)
              .whereType<TmdbMatch>()
              .toList()
        : <TmdbMatch>[];
    await _writeCacheList(key, out);
    return out;
  }

  /// Downloads artwork into the operator's own `artwork/` folder and returns
  /// the local path.
  ///
  /// Local, not a URL, on purpose: a television on a venue's network should
  /// render its rails without a round trip per poster, and the library has to
  /// keep looking right when the connection drops.
  ///
  /// Returns null on any failure, and returns the existing file without
  /// re-fetching when it is already there.
  Future<String?> downloadImage(
    String? urlPath, {
    required String basename,
    String size = 'w500',
  }) async {
    if (!enabled || urlPath == null || urlPath.isEmpty) return null;
    final extension = p.extension(urlPath).isEmpty
        ? '.jpg'
        : p.extension(urlPath);
    final dest = p.join(
      (await TheyeStorage.artworkDir()).path,
      '$basename$extension',
    );
    final file = File(dest);
    if (await file.exists() && await file.length() > 0) return dest;

    try {
      final response = await _http
          .get(Uri.parse('$_imageHost/$size$urlPath'))
          .timeout(_timeout);
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
      await file.writeAsBytes(response.bodyBytes);
      return dest;
    } catch (_) {
      // Network, DNS, disk — the caller's fallback is the operator's own
      // artwork or the initials card, both of which are fine.
      return null;
    }
  }

  Future<Map<String, dynamic>?> _get(
    String path,
    Map<String, String> params,
  ) async {
    try {
      final uri = Uri.https(_host, '/3/$path', {
        ...params,
        'api_key': apiKey.trim(),
      });
      final response = await _http.get(uri).timeout(_timeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------ cache

  Future<_CachedLookup?> _readCache(String key, {Duration? ttl}) async {
    if (!cache) return null;
    final row = await MovieBoxDatabase.instance.readTmdbCache(key);
    if (row == null) return null;
    final fetched = DateTime.tryParse(row.fetchedAt);
    if (fetched == null) return null;
    if (DateTime.now().difference(fetched) > (ttl ?? cacheTtl)) return null;
    try {
      final decoded = jsonDecode(row.payload);
      if (decoded is List) {
        return _CachedLookup(
          list: decoded
              .whereType<Map<String, dynamic>>()
              .map(TmdbMatch.fromJson)
              .toList(),
        );
      }
      if (decoded is Map<String, dynamic> && decoded.isNotEmpty) {
        return _CachedLookup(match: TmdbMatch.fromJson(decoded));
      }
      return const _CachedLookup(); // cached miss
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCache(String key, TmdbMatch? match) async {
    if (!cache) return;
    await MovieBoxDatabase.instance.writeTmdbCache(
      key: key,
      tmdbId: match?.tmdbId,
      payload: jsonEncode(match?.toJson() ?? const <String, dynamic>{}),
    );
  }

  Future<void> _writeCacheList(String key, List<TmdbMatch> matches) async {
    if (!cache) return;
    await MovieBoxDatabase.instance.writeTmdbCache(
      key: key,
      payload: jsonEncode(matches.map((m) => m.toJson()).toList()),
    );
  }

  void close() => _http.close();
}

class _CachedLookup {
  const _CachedLookup({this.match, this.list = const []});
  final TmdbMatch? match;
  final List<TmdbMatch> list;
}

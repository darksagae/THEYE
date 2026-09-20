import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../config/theye_storage.dart';
import '../db/movie_box_database.dart';
import '../models/models.dart';

/// One Internet Archive item, before it becomes a catalogue entry.
class ArchiveItem {
  const ArchiveItem({
    required this.identifier,
    required this.name,
    this.year,
    this.synopsis = '',
    this.downloads,
  });

  final String identifier;
  final String name;
  final int? year;
  final String synopsis;
  final int? downloads;

  /// The Archive's own thumbnail service. A URL rather than a downloaded file
  /// because these titles are being browsed, not yet owned — nothing is
  /// written to the operator's disk until they choose to add one.
  String get thumbnailUrl => 'https://archive.org/services/img/$identifier';

  String get detailsUrl => 'https://archive.org/details/$identifier';
}

/// Playable, freely redistributable films from the Internet Archive.
///
/// This is the deliberate answer to "can we just pull in all the movies". The
/// short version is in `build/PROPOSALS/movie-box/PROPOSAL.md`: no legitimate
/// API streams current commercial films, because those are licensed per-title
/// and per-territory. What *does* exist is the Archive's `feature_films`
/// collection — tens of thousands of public-domain and openly-licensed titles
/// with real, directly streamable URLs and no licence to breach.
///
/// So Movie Box can ship a browse-and-add screen that fills an empty install
/// with genuinely playable content on day one, which is what the ask was
/// actually for, without putting the operator — or THEYE — on the wrong end of
/// a takedown.
///
/// Everything lands in the existing nullable `source_uri` column, which is the
/// reason that column was carried from the first schema.
class ArchiveOrgSource {
  ArchiveOrgSource({http.Client? httpClient})
    : _http = httpClient ?? http.Client();

  final http.Client _http;

  static const _timeout = Duration(seconds: 20);

  /// The Archive's curated public-domain feature films. Not a collection
  /// anyone can upload into -- an operator's own items live under their
  /// account, which is why [browse] takes a scope at all.
  static const defaultScope = 'collection:(feature_films)';

  /// Formats the Archive derives, best first. `h.264` is the one a television
  /// decodes in hardware; the others are fallbacks for older items that were
  /// never re-derived.
  static const _preferredFormats = [
    'h.264',
    'h.264 IA',
    'MPEG4',
    '512Kb MPEG4',
    'Ogg Video',
  ];

  /// Search the public-domain feature-film collection.
  ///
  /// [query] is optional — an empty one browses the collection by popularity,
  /// which is what an operator wants when they open the screen with nothing in
  /// mind. Returns an empty list rather than throwing on any failure.
  ///
  /// [scope] selects which corner of the Archive to look in. It defaults to
  /// the public-domain feature-film collection; an operator who has uploaded
  /// their own openly-licensed films passes their own query instead --
  /// `subject:("theyemoviebox")` or `uploader:("films@example.com")`, both of
  /// which advancedsearch.php accepts. `mediatype:(movies)` is added either
  /// way, because an account's uploads are rarely all film.
  Future<List<ArchiveItem>> browse({
    String query = '',
    String scope = defaultScope,
    int page = 1,
    int rows = 40,
  }) async {
    final base = scope.trim().isEmpty ? defaultScope : scope.trim();
    final q = query.trim().isEmpty
        ? '$base AND mediatype:(movies)'
        : '$base AND mediatype:(movies) AND title:(${_escape(query)})';

    final uri = Uri.https('archive.org', '/advancedsearch.php', {
      'q': q,
      'fl[]': 'identifier',
      'rows': '$rows',
      'page': '$page',
      'sort[]': 'downloads desc',
      'output': 'json',
    });
    // Uri's map form keeps only the last value for a repeated key, so the
    // remaining fl[] fields are appended by hand.
    final withFields = Uri.parse(
      '$uri&fl%5B%5D=title&fl%5B%5D=year&fl%5B%5D=description'
      '&fl%5B%5D=downloads',
    );

    try {
      final response = await _http.get(withFields).timeout(_timeout);
      if (response.statusCode != 200) return const [];
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return const [];
      final docs = (decoded['response'] as Map<String, dynamic>?)?['docs'];
      if (docs is! List) return const [];
      return docs
          .whereType<Map<String, dynamic>>()
          .map(_itemFromDoc)
          .whereType<ArchiveItem>()
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// Resolves an item to something the player can actually open.
  ///
  /// Two requests are unavoidable: search returns identifiers, and only the
  /// per-item metadata says which derivative files exist. Returns null when
  /// the item has no video derivative — some `feature_films` entries are
  /// stills or audio, and a catalogue entry that cannot play is worse than a
  /// missing one.
  Future<MediaTitle?> resolve(ArchiveItem item) async {
    try {
      final response = await _http
          .get(Uri.https('archive.org', '/metadata/${item.identifier}'))
          .timeout(_timeout);
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) return null;

      final files = decoded['files'];
      if (files is! List) return null;

      Map<String, dynamic>? best;
      var bestRank = _preferredFormats.length;
      for (final raw in files.whereType<Map<String, dynamic>>()) {
        final rank = _preferredFormats.indexOf('${raw['format']}');
        if (rank < 0 || rank >= bestRank) continue;
        best = raw;
        bestRank = rank;
      }
      if (best == null) return null;

      final metadata = (decoded['metadata'] as Map<String, dynamic>?) ?? {};
      return MediaTitle(
        name: item.name,
        year: item.year ?? _yearOf(metadata['date']),
        synopsis: _stripHtml(item.synopsis),
        sourceUri:
            'https://archive.org/download/${item.identifier}/'
            '${Uri.encodeComponent('${best['name']}')}',
        posterPath: item.thumbnailUrl,
        durationSeconds: _seconds(best['length']),
      );
    } catch (_) {
      return null;
    }
  }

  /// Resolves and saves, returning how many actually made it in.
  ///
  /// Items are added one at a time and failures are counted rather than
  /// thrown: adding fifty titles where three have no video derivative should
  /// leave forty-seven in the library, not none.
  Future<ImportOutcome> addAll(
    List<ArchiveItem> items, {
    void Function(int done, int total)? onProgress,
    // Movies by default -- the shelf every Discover-added item has always
    // landed on. A caller browsing a collection that is obviously something
    // else (Archive's own `classic_tv`, say) can name the shelves that
    // actually fit instead; naming more than one files the same item on
    // several shelves at once, the way a kids' cartoon is a Short too.
    List<String> shelves = const ['Movies'],
  }) async {
    final db = MovieBoxDatabase.instance;
    final categories = await db.categories();
    final targets = categories.where((c) => shelves.contains(c.name)).toList();

    var added = 0;
    var skipped = 0;
    for (var i = 0; i < items.length; i++) {
      final title = await resolve(items[i]);
      if (title == null) {
        skipped++;
      } else {
        title.posterPath =
            await cacheThumbnail(items[i]) ?? items[i].thumbnailUrl;
        try {
          final id = await db.upsertTitle(title);
          for (final shelf in targets) {
            await db.assignCategory(id, shelf.id!);
          }
          added++;
        } on ArgumentError {
          skipped++;
        }
      }
      onProgress?.call(i + 1, items.length);
    }
    return ImportOutcome(added: added, skipped: skipped);
  }

  /// Pulls the item's thumbnail into the operator's own `artwork/` folder.
  ///
  /// Browsing shows the remote URL, which costs nothing while the operator is
  /// only looking. Adding is the point at which the title becomes theirs, so
  /// the art comes down with it — a television whose network is out should
  /// still render its own library.
  ///
  /// Returns null on any failure; the caller then keeps the remote URL, which
  /// still renders whenever there is a connection.
  Future<String?> cacheThumbnail(ArchiveItem item) async {
    final dest = p.join(
      (await TheyeStorage.artworkDir()).path,
      'ia_${item.identifier}.jpg',
    );
    final file = File(dest);
    if (await file.exists() && await file.length() > 0) return dest;
    try {
      final response = await _http
          .get(Uri.parse(item.thumbnailUrl))
          .timeout(_timeout);
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
      await file.writeAsBytes(response.bodyBytes);
      return dest;
    } catch (_) {
      return null;
    }
  }

  static ArchiveItem? _itemFromDoc(Map<String, dynamic> doc) {
    final identifier = doc['identifier'];
    if (identifier is! String || identifier.isEmpty) return null;
    // `title` comes back as a string usually and a list occasionally, because
    // the Archive lets an item carry the field more than once.
    final rawTitle = doc['title'];
    final name = rawTitle is List
        ? rawTitle.join(' ')
        : '${rawTitle ?? identifier}';
    final rawDescription = doc['description'];
    return ArchiveItem(
      identifier: identifier,
      name: name.trim().isEmpty ? identifier : name.trim(),
      year: _yearOf(doc['year']),
      synopsis: rawDescription is List
          ? rawDescription.join(' ')
          : '${rawDescription ?? ''}',
      downloads: (doc['downloads'] as num?)?.toInt(),
    );
  }

  /// The Archive dates items as `1938`, `1938-01-01` or a full timestamp.
  static int? _yearOf(Object? raw) {
    if (raw is int) return _plausible(raw);
    if (raw is String && raw.length >= 4) {
      return _plausible(int.tryParse(raw.substring(0, 4)));
    }
    return null;
  }

  static int? _plausible(int? year) =>
      (year != null && year >= 1880 && year <= DateTime.now().year + 5)
      ? year
      : null;

  /// File lengths arrive as `"4646.42"` seconds or `"1:17:26"`.
  static int? _seconds(Object? raw) {
    if (raw == null) return null;
    final text = '$raw';
    final asNumber = double.tryParse(text);
    if (asNumber != null) return asNumber.round();
    final parts = text.split(':').map(double.tryParse).toList();
    if (parts.any((p) => p == null)) return null;
    var total = 0.0;
    for (final part in parts) {
      total = total * 60 + part!;
    }
    return total.round();
  }

  /// Archive descriptions are HTML. The rails and detail screen render plain
  /// text, so an unstripped one shows raw `<a href=...>` to the viewer.
  static String _stripHtml(String raw) => raw
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Lucene special characters, escaped so a title with a colon or a bracket
  /// searches literally instead of failing the query.
  static String _escape(String query) =>
      query.replaceAllMapped(RegExp(r'[+\-&|!(){}\[\]^"~*?:\\/]'), (m) => ' ');

  void close() => _http.close();

  /// Test seams for the parsing rules, which are where the surprises live.
  static int? debugSeconds(Object? raw) => _seconds(raw);
  static String debugStripHtml(String raw) => _stripHtml(raw);
  static ArchiveItem? debugItemFromDoc(Map<String, dynamic> doc) =>
      _itemFromDoc(doc);
}

/// Same shape as [ImportResult] in `catalogue_import.dart`, kept separate so
/// this file does not depend on the folder-scan importer.
class ImportOutcome {
  const ImportOutcome({this.added = 0, this.skipped = 0});

  final int added;
  final int skipped;

  String get summary => 'Added $added, skipped $skipped.';
}

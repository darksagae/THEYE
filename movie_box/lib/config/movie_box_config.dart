import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'theye_storage.dart';

/// How the operator's catalogue gets into the app.
enum CatalogueSource {
  /// Scan a folder the operator points at, and treat what is there as the
  /// library. The common case for a venue with its own media on a local disk.
  folderScan,

  /// Read a JSON manifest the operator maintains, which may name local files
  /// or URLs they control.
  manifest,
}

/// The operator's profile: everything that makes this install *theirs*.
///
/// Deliberately much smaller than the POS products' `PosProfile`. Movie Box
/// takes no payments and keeps no books, so tax settings, receipt formats,
/// barcode devices and the financial-year genesis all drop out. What is left is
/// identity, where the catalogue comes from, and playback defaults.
class MovieBoxProfile {
  MovieBoxProfile({
    this.operatorName = '',
    this.tagline = '',
    this.logoPath,
    this.catalogueSource = CatalogueSource.folderScan,
    this.cataloguePath = '',
    this.omdbApiKey = defaultOmdbApiKey,
    this.resumeThresholdPercent = 95,
    this.autoplayNextEpisode = true,
    this.setupComplete = true,
  });

  /// Temporary OMDb key until a TMDB key is provisioned. Overridable in
  /// Settings.
  static const defaultOmdbApiKey = '4ae7b057';

  String operatorName;
  String tagline;
  String? logoPath;

  CatalogueSource catalogueSource;

  /// Folder to scan, or path/URL of the manifest, depending on
  /// [catalogueSource].
  String cataloguePath;

  /// The operator's own TMDB key, entered in Settings.
  ///
  /// Deliberately not bundled with the app. A shipped key would be shared by
  /// every install, is trivially extractable from an APK, and gets revoked the
  /// moment one client hammers it — taking every other client's artwork down
  /// with it. Keys are free from themoviedb.org.
  ///
  /// Empty means metadata lookup is simply off; nothing else changes.
  String tmdbApiKey;

  /// Past this percentage a title counts as finished and leaves Continue
  /// Watching, rather than sitting there at "99% watched" forever.
  int resumeThresholdPercent;

  bool autoplayNextEpisode;
  bool setupComplete;

  /// Initials shown when no logo has been uploaded. Never a bundled image —
  /// see [CompanyLogo] in theye_ui.
  String get initials {
    final words = operatorName.trim().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return '';
    if (words.length == 1) {
      final w = words.first;
      return (w.length == 1 ? w : w.substring(0, 2)).toUpperCase();
    }
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  Map<String, dynamic> toJson() => {
    'operatorName': operatorName,
    'tagline': tagline,
    'logoPath': logoPath,
    'catalogueSource': catalogueSource.name,
    'cataloguePath': cataloguePath,
    'tmdbApiKey': tmdbApiKey,
    'resumeThresholdPercent': resumeThresholdPercent,
    'autoplayNextEpisode': autoplayNextEpisode,
    'setupComplete': setupComplete,
  };

  factory MovieBoxProfile.fromJson(Map<String, dynamic> j) => MovieBoxProfile(
    operatorName: (j['operatorName'] ?? '') as String,
    tagline: (j['tagline'] ?? '') as String,
    logoPath: j['logoPath'] as String?,
    catalogueSource: CatalogueSource.values.firstWhere(
      (e) => e.name == j['catalogueSource'],
      orElse: () => CatalogueSource.folderScan,
    ),
    cataloguePath: (j['cataloguePath'] ?? '') as String,
    tmdbApiKey: (j['tmdbApiKey'] ?? '') as String,
    resumeThresholdPercent: (j['resumeThresholdPercent'] ?? 95) as int,
    autoplayNextEpisode: (j['autoplayNextEpisode'] ?? true) as bool,
    setupComplete: (j['setupComplete'] ?? false) as bool,
  );

  /// Same rule the POS products enforce, for the same reason: a name this
  /// short is almost always a typo, and one this long breaks every header it
  /// has to sit in.
  static String? validateName(String name) {
    final trimmed = name.trim();
    if (trimmed.length < 4) return 'Name must be at least 4 characters';
    if (trimmed.split(RegExp(r'\s+')).length > 10) {
      return 'Name must be 10 words or fewer';
    }
    return null;
  }
}

/// Singleton holding the profile, matching how every other THEYE product does
/// it (`PosConfig.instance`).
class MovieBoxConfig {
  MovieBoxConfig._();
  static final MovieBoxConfig instance = MovieBoxConfig._();

  MovieBoxProfile profile = MovieBoxProfile();
  Uint8List? _logoCache;

  static const _profileFile = 'movie_box_profile.json';

  Future<MovieBoxProfile> load() async {
    final file = File(p.join((await TheyeStorage.companyDir()).path, _profileFile));
    if (await file.exists()) {
      try {
        profile = MovieBoxProfile.fromJson(
          jsonDecode(await file.readAsString()) as Map<String, dynamic>,
        );
      } on FormatException {
        // A corrupt profile should not brick the app into a crash loop. Fall
        // back to defaults, which sends the operator through setup again.
        profile = MovieBoxProfile();
      }
      await _reanchorLogo();
    }
    return profile;
  }

  Future<void> save() async {
    final file = File(p.join((await TheyeStorage.companyDir()).path, _profileFile));
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(profile.toJson()),
    );
  }

  /// Copies the chosen file into the operator's own folder, so the logo keeps
  /// working after the original is moved or the machine is re-imaged.
  Future<void> importLogo(String sourcePath) async {
    final src = File(sourcePath);
    if (!await src.exists()) return;
    final dest = p.join(
      (await TheyeStorage.companyDir()).path,
      'logo${p.extension(sourcePath)}',
    );
    await src.copy(dest);
    profile.logoPath = dest;
    _logoCache = null;
    await save();
  }

  /// Bytes for [CompanyLogo]. Null when the operator has not uploaded one —
  /// which renders their initials, never someone else's artwork.
  Future<Uint8List?> logoBytes() async {
    final cached = _logoCache;
    if (cached != null) return cached;
    final path = profile.logoPath;
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    return _logoCache = await file.readAsBytes();
  }

  /// A profile restored onto a different machine carries a stale absolute
  /// path. The file itself lives in our own folder, so re-point at it there.
  Future<void> _reanchorLogo() async {
    final path = profile.logoPath;
    if (path == null || path.isEmpty) return;
    if (await File(path).exists()) return;
    final rehomed = p.join(
      (await TheyeStorage.companyDir()).path,
      p.basename(path),
    );
    profile.logoPath = await File(rehomed).exists() ? rehomed : null;
    _logoCache = null;
  }
}

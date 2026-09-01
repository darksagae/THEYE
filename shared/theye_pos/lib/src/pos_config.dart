import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:path/path.dart' as p;

import 'theye_storage.dart';

/// Whether the product runs offline, against a cloud database, or both.
enum OperationMode { offlineOnly, onlineOnly, both }

/// The company that bought this install: everything that makes it theirs.
///
/// Shared across the POS products because these questions are the same
/// everywhere — a pharmacy and a school both have a name, a logo, a currency
/// and a tax registration. Anything genuinely product-specific belongs on the
/// product's own config, not here.
class PosProfile {
  PosProfile({
    this.companyName = '',
    this.tagline = '',
    this.logoPath,
    this.loginImagePath,
    this.mode = OperationMode.offlineOnly,
    this.country = '',
    this.city = '',
    this.address = '',
    this.phonePrimary = '',
    this.phoneSecondary = '',
    this.email = '',
    this.currency = 'UGX',
    this.taxId = '',
    this.vatRate = 0,
    this.receiptFooter = '',
    this.receiptFormat = 'classicRoll',
    this.financialYearStart,
    this.branchName = '',
    this.siteId = 'main',
    this.cloudDatabaseUrl = '',
    this.setupComplete = false,
  });

  String companyName;
  String tagline;
  String? logoPath;
  String? loginImagePath;

  OperationMode mode;

  String country;
  String city;
  String address;
  String phonePrimary;
  String phoneSecondary;
  String email;

  String currency;

  /// Tax registration number (TIN/TRN). Empty where the company is not
  /// registered.
  String taxId;

  /// Percent. Zero means the product posts no VAT lines at all — see
  /// [Ledger.configure].
  double vatRate;

  String receiptFooter;
  /// Which of the twenty receipt designs this shop prints.
  ///
  /// Stored by name rather than by index so that adding a design, or removing
  /// one, cannot silently change what an existing shop prints.
  String receiptFormat;
  DateTime? financialYearStart;
  String branchName;

  /// Which till, campus or block of flats this install is, inside the
  /// company's own cloud database.
  ///
  /// Every mirrored row carries it, so two shops sharing one cloud database
  /// sit side by side without colliding. Empty is read as `main`, which is
  /// what a single-site company gets without being asked.
  String siteId;

  /// The company's own cloud Postgres, as a connection string.
  ///
  /// Empty means the mirror does nothing, whatever [mode] says. The setup
  /// wizard asks for this when an online mode is chosen — it used to ask for
  /// the mode alone, so a buyer could finish setup in "both" and have the
  /// uplink silently disabled with nothing anywhere saying so.
  ///
  /// Stored in `pos_profile.json` in plain text, beside the SMTP password and
  /// the SMS key. That is a known and separate problem: this string embeds a
  /// password that can read and write the whole cloud database, and the file
  /// has no encryption, no keychain and no restricted mode.
  String cloudDatabaseUrl;

  /// Whether this install mirrors to the cloud at all.
  bool get usesCloud => mode != OperationMode.offlineOnly;

  bool setupComplete;

  /// Initials for the logo placeholder, when no logo has been uploaded.
  String get initials {
    final words = companyName.trim().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return '';
    if (words.length == 1) {
      final w = words.first;
      return (w.length == 1 ? w : w.substring(0, 2)).toUpperCase();
    }
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  /// The rule the existing products enforce: long enough to be deliberate,
  /// short enough to fit a receipt header.
  static String? validateCompanyName(String name) {
    final trimmed = name.trim();
    if (trimmed.length < 4) return 'Company name must be at least 4 characters';
    if (trimmed.split(RegExp(r'\s+')).length > 10) {
      return 'Company name must be 10 words or fewer';
    }
    return null;
  }

  static const logoSpec =
      'PNG with transparent background, square, 512×512 px minimum, max 1 MB.';

  Map<String, dynamic> toJson() => {
    'companyName': companyName,
    'tagline': tagline,
    'logoPath': logoPath,
    'loginImagePath': loginImagePath,
    'mode': mode.name,
    'country': country,
    'city': city,
    'address': address,
    'phonePrimary': phonePrimary,
    'phoneSecondary': phoneSecondary,
    'email': email,
    'currency': currency,
    'taxId': taxId,
    'vatRate': vatRate,
    'receiptFooter': receiptFooter,
        'receiptFormat': receiptFormat,
    'financialYearStart': financialYearStart?.toIso8601String(),
    'branchName': branchName,
    'siteId': siteId,
    'cloudDatabaseUrl': cloudDatabaseUrl,
    'setupComplete': setupComplete,
  };

  factory PosProfile.fromJson(Map<String, dynamic> j) => PosProfile(
    companyName: (j['companyName'] ?? '') as String,
    tagline: (j['tagline'] ?? '') as String,
    logoPath: j['logoPath'] as String?,
    loginImagePath: j['loginImagePath'] as String?,
    mode: OperationMode.values.firstWhere(
      (e) => e.name == j['mode'],
      orElse: () => OperationMode.offlineOnly,
    ),
    country: (j['country'] ?? '') as String,
    city: (j['city'] ?? '') as String,
    address: (j['address'] ?? '') as String,
    phonePrimary: (j['phonePrimary'] ?? '') as String,
    phoneSecondary: (j['phoneSecondary'] ?? '') as String,
    email: (j['email'] ?? '') as String,
    currency: (j['currency'] ?? 'UGX') as String,
    taxId: (j['taxId'] ?? '') as String,
    vatRate: ((j['vatRate'] ?? 0) as num).toDouble(),
    receiptFooter: (j['receiptFooter'] ?? '') as String,
    receiptFormat: (j['receiptFormat'] ?? 'classicRoll') as String,
    financialYearStart: DateTime.tryParse(
      (j['financialYearStart'] ?? '') as String,
    ),
    branchName: (j['branchName'] ?? '') as String,
    // `??` on the emptiness check rather than on the value: a profile written
    // before this field existed has no key at all, and a non-nullable String
    // cannot take the null that a plain `j['siteId'] ?? 'main'` would let
    // through when the key is present and empty.
    siteId: switch ((j['siteId'] ?? '').toString().trim()) {
      '' => 'main',
      final s => s,
    },
    cloudDatabaseUrl: (j['cloudDatabaseUrl'] ?? '') as String,
    setupComplete: (j['setupComplete'] ?? false) as bool,
  );
}

/// Singleton holding the company profile.
class PosConfig {
  PosConfig._();
  static final PosConfig instance = PosConfig._();

  PosProfile profile = PosProfile();
  Uint8List? _logoCache;
  Uint8List? _loginImageCache;

  /// Bumped whenever the logo changes.
  ///
  /// Without this, importing a logo updates the Settings preview but leaves the
  /// sidebar showing the old initials until the app is restarted — which reads
  /// as "it did not work" at the exact moment the operator is checking whether
  /// it did. Anything that paints the logo listens to this.
  final ValueNotifier<int> logoRevision = ValueNotifier<int>(0);

  static const _profileFile = 'pos_profile.json';

  Future<PosProfile> load() async {
    final file = File(
      p.join((await TheyeStorage.companyDir()).path, _profileFile),
    );
    if (await file.exists()) {
      try {
        profile = PosProfile.fromJson(
          jsonDecode(await file.readAsString()) as Map<String, dynamic>,
        );
      } on FormatException {
        // A corrupt profile must not brick the till into a crash loop on the
        // morning of trade. Fall back to defaults, which reruns setup.
        profile = PosProfile();
      }
      await _reanchorLogo();
      await _reanchorLoginImage();
    }
    return profile;
  }

  Future<void> save() async {
    final file = File(
      p.join((await TheyeStorage.companyDir()).path, _profileFile),
    );
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert(profile.toJson()),
    );
  }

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
    logoRevision.value++;
  }

  /// Bytes for [CompanyLogo]. Null when none has been uploaded, which renders
  /// the company's initials — never another company's artwork.
  Future<Uint8List?> logoBytes() async {
    final cached = _logoCache;
    if (cached != null) return cached;
    final path = profile.logoPath;
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    return _logoCache = await file.readAsBytes();
  }

  /// The picture shown behind the sign-in form. Optional — the login screen
  /// falls back to a themed gradient and an icon when none is set, never to
  /// another company's artwork.
  Future<void> importLoginImage(String sourcePath) async {
    final src = File(sourcePath);
    if (!await src.exists()) return;
    final dest = p.join(
      (await TheyeStorage.companyDir()).path,
      'login_image${p.extension(sourcePath)}',
    );
    await src.copy(dest);
    profile.loginImagePath = dest;
    _loginImageCache = null;
    await save();
  }

  /// Bytes for the login screen's background. Null when none has been set.
  Future<Uint8List?> loginImageBytes() async {
    final cached = _loginImageCache;
    if (cached != null) return cached;
    final path = profile.loginImagePath;
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    return _loginImageCache = await file.readAsBytes();
  }

  /// A profile restored onto another machine carries a stale absolute path, but
  /// the file itself sits in our own folder. Re-point at it there.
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

  /// See [_reanchorLogo] — the same fix, for the login image.
  Future<void> _reanchorLoginImage() async {
    final path = profile.loginImagePath;
    if (path == null || path.isEmpty) return;
    if (await File(path).exists()) return;
    final rehomed = p.join(
      (await TheyeStorage.companyDir()).path,
      p.basename(path),
    );
    profile.loginImagePath = await File(rehomed).exists() ? rehomed : null;
    _loginImageCache = null;
  }
}

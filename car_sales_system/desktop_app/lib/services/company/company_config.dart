import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueNotifier, visibleForTesting;
import 'package:flutter/painting.dart' show FileImage;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// How the company runs its data layer.
enum OperationMode { offlineOnly, onlineOnly, both }

/// The 4 built-in invoice layouts. `classic` is the frame's original design.
/// Company-selectable invoice layouts. One is active at a time.
///
/// The first four are the originals; the sixteen after them are the formats
/// added with `invoice_format_catalog.dart` and `invoice_format_pdfs.dart`,
/// which name every one of these and will not compile without them.
///
/// **Order is the storage format.** `CompanyProfile.fromJson` resolves the
/// saved value by name, but the mirror and the web read the Dart index, so a
/// constant inserted rather than appended silently relabels every invoice
/// already saved. Append only.
enum InvoiceFormatId {
  classic,
  modern,
  minimal,
  elegant,
  dealJacket,
  franchiseShowroom,
  commercialExport,
  proforma,
  luxuryNoir,
  vatTaxInvoice,
  compactSheet,
  splitPayment,
  ledgerGrid,
  letterhead,
  exportPacking,
  workshopBay,
  quoteProposal,
  spineBand,
  saleCertificate,
  tellerStrip,
}

/// What replaces the ".... Business & Logistics Partner" tagline block
/// at the bottom of the invoice.
enum SignatureBlockType { signature, qrCode, stamp }

/// Which control-center apps the company uses.
enum ControlCenterChoice { phoneApp, desktopApp, both }

/// Bank details in the exact order they appear on the invoice.
class BankInfo {
  String payee;
  String bankName;
  String bankAddress;
  String bankCode;
  String branchCode;
  String swiftCode;
  String accountNameUgx;
  String accountNumberUgx;
  String accountNameUsd;
  String accountNumberUsd;
  String mobileMoneyName;
  String mobileMoneyNumber;

  BankInfo({
    this.payee = '',
    this.bankName = '',
    this.bankAddress = '',
    this.bankCode = '',
    this.branchCode = '',
    this.swiftCode = '',
    this.accountNameUgx = 'Ugx',
    this.accountNumberUgx = '',
    this.accountNameUsd = 'USD',
    this.accountNumberUsd = '',
    this.mobileMoneyName = '',
    this.mobileMoneyNumber = '',
  });

  Map<String, dynamic> toJson() => {
        'payee': payee,
        'bankName': bankName,
        'bankAddress': bankAddress,
        'bankCode': bankCode,
        'branchCode': branchCode,
        'swiftCode': swiftCode,
        'accountNameUgx': accountNameUgx,
        'accountNumberUgx': accountNumberUgx,
        'accountNameUsd': accountNameUsd,
        'accountNumberUsd': accountNumberUsd,
        'mobileMoneyName': mobileMoneyName,
        'mobileMoneyNumber': mobileMoneyNumber,
      };

  factory BankInfo.fromJson(Map<String, dynamic> j) => BankInfo(
        payee: j['payee'] ?? '',
        bankName: j['bankName'] ?? '',
        bankAddress: j['bankAddress'] ?? '',
        bankCode: j['bankCode'] ?? '',
        branchCode: j['branchCode'] ?? '',
        swiftCode: j['swiftCode'] ?? '',
        accountNameUgx: j['accountNameUgx'] ?? 'Ugx',
        accountNumberUgx: j['accountNumberUgx'] ?? '',
        accountNameUsd: j['accountNameUsd'] ?? 'USD',
        accountNumberUsd: j['accountNumberUsd'] ?? '',
        mobileMoneyName: j['mobileMoneyName'] ?? '',
        mobileMoneyNumber: j['mobileMoneyNumber'] ?? '',
      );
}

/// Social handles as they appear on the invoice footer.
class Socials {
  String facebook;
  String instagram;
  String tiktok;
  String whatsapp;
  String handle; // generic @handle shown next to icons

  Socials({
    this.facebook = '',
    this.instagram = '',
    this.tiktok = '',
    this.whatsapp = '',
    this.handle = '',
  });

  Map<String, dynamic> toJson() => {
        'facebook': facebook,
        'instagram': instagram,
        'tiktok': tiktok,
        'whatsapp': whatsapp,
        'handle': handle,
      };

  factory Socials.fromJson(Map<String, dynamic> j) => Socials(
        facebook: j['facebook'] ?? '',
        instagram: j['instagram'] ?? '',
        tiktok: j['tiktok'] ?? '',
        whatsapp: j['whatsapp'] ?? '',
        handle: j['handle'] ?? '',
      );
}

/// Everything the setup questionnaire collects about the buying company.
class CompanyProfile {
  String companyName;
  String tagline;
  String logoPath; // absolute path of the uploaded logo inside the profile dir
  OperationMode mode;
  InvoiceFormatId invoiceFormat;
  BankInfo bank;
  String addressLine; // e.g. "P.O. Box 198323, Kampala - Uganda"
  String phone1;
  String phone2;
  String email;
  Socials socials;
  SignatureBlockType signatureBlock;
  String signatureImagePath; // signature or stamp image
  String qrData; // payload when signatureBlock == qrCode ('' => auto)
  ControlCenterChoice controlCenter;
  /// Default TT (telegraphic transfer) charge in USD added to every Phase 1
  /// invoice. Inherited from the reference dealer as a flat 40; each company
  /// sets its own, and the invoice form still allows a per-invoice override.
  double ttChargeUsd;
  bool websiteEnabled;
  String websiteDomain;
  // Per-company cloud credentials (filled by 7VoidLabs on provisioning).
  // Per-company cloud (provisioned for that buyer — never a shared 7Void URL).
  String cloudApiUrl;
  String cloudProjectId;
  String cloudAnonKey;
  String neonDatabaseUrl;
  bool setupComplete;

  CompanyProfile({
    this.companyName = '',
    this.tagline = '',
    this.logoPath = '',
    this.mode = OperationMode.offlineOnly,
    this.invoiceFormat = InvoiceFormatId.classic,
    BankInfo? bank,
    this.addressLine = '',
    this.phone1 = '',
    this.phone2 = '',
    this.email = '',
    Socials? socials,
    this.signatureBlock = SignatureBlockType.signature,
    this.signatureImagePath = '',
    this.qrData = '',
    this.controlCenter = ControlCenterChoice.desktopApp,
    this.ttChargeUsd = 40,
    this.websiteEnabled = false,
    this.websiteDomain = '',
    this.cloudApiUrl = '',
    this.cloudProjectId = '',
    this.cloudAnonKey = '',
    this.neonDatabaseUrl = '',
    this.setupComplete = false,
  })  : bank = bank ?? BankInfo(),
        socials = socials ?? Socials();

  bool get usesCloud => mode != OperationMode.offlineOnly;

  /// Online *and* pointed at a cloud of this company's own.
  ///
  /// Distinct from [usesCloud]: a company can have chosen an online mode and
  /// not yet been provisioned, and a sync that fires in that window posts to
  /// an empty address. The uplink and the two services that push records check
  /// this rather than the mode.
  bool get hasOwnCloud => usesCloud && cloudApiUrl.trim().isNotEmpty;
  bool get usesLocalDb => mode != OperationMode.onlineOnly;
  bool get usesPhoneApp => controlCenter != ControlCenterChoice.desktopApp;
  bool get usesDesktopApp => controlCenter != ControlCenterChoice.phoneApp;

  Map<String, dynamic> toJson() => {
        'companyName': companyName,
        'tagline': tagline,
        'logoPath': logoPath,
        'mode': mode.name,
        'invoiceFormat': invoiceFormat.name,
        'bank': bank.toJson(),
        'addressLine': addressLine,
        'phone1': phone1,
        'phone2': phone2,
        'email': email,
        'socials': socials.toJson(),
        'signatureBlock': signatureBlock.name,
        'signatureImagePath': signatureImagePath,
        'qrData': qrData,
        'controlCenter': controlCenter.name,
        'ttChargeUsd': ttChargeUsd,
        'websiteEnabled': websiteEnabled,
        'websiteDomain': websiteDomain,
        'cloudApiUrl': cloudApiUrl,
        'cloudProjectId': cloudProjectId,
        'cloudAnonKey': cloudAnonKey,
        'neonDatabaseUrl': neonDatabaseUrl,
        'setupComplete': setupComplete,
      };

  factory CompanyProfile.fromJson(Map<String, dynamic> j) => CompanyProfile(
        companyName: j['companyName'] ?? '',
        tagline: j['tagline'] ?? '',
        logoPath: j['logoPath'] ?? '',
        mode: OperationMode.values.firstWhere(
            (m) => m.name == j['mode'],
            orElse: () => OperationMode.offlineOnly),
        invoiceFormat: InvoiceFormatId.values.firstWhere(
            (f) => f.name == j['invoiceFormat'],
            orElse: () => InvoiceFormatId.classic),
        bank: BankInfo.fromJson(j['bank'] ?? {}),
        addressLine: j['addressLine'] ?? '',
        phone1: j['phone1'] ?? '',
        phone2: j['phone2'] ?? '',
        email: j['email'] ?? '',
        socials: Socials.fromJson(j['socials'] ?? {}),
        signatureBlock: SignatureBlockType.values.firstWhere(
            (s) => s.name == j['signatureBlock'],
            orElse: () => SignatureBlockType.signature),
        signatureImagePath: j['signatureImagePath'] ?? '',
        qrData: j['qrData'] ?? '',
        controlCenter: ControlCenterChoice.values.firstWhere(
            (c) => c.name == j['controlCenter'],
            orElse: () => ControlCenterChoice.desktopApp),
        ttChargeUsd: (j['ttChargeUsd'] as num?)?.toDouble() ?? 40,
        websiteEnabled: j['websiteEnabled'] ?? false,
        websiteDomain: j['websiteDomain'] ?? '',
        cloudApiUrl: j['cloudApiUrl'] ?? '',
        cloudProjectId: j['cloudProjectId'] ?? '',
        cloudAnonKey: j['cloudAnonKey'] ?? '',
        neonDatabaseUrl: j['neonDatabaseUrl'] ?? '',
        setupComplete: j['setupComplete'] ?? false,
      );
}

/// Singleton that loads/saves the company profile and serves branding assets
/// (logo, signature/stamp) everywhere the frame previously used the reference
/// company's assets. The frame ships with no company artwork of its own — when
/// nothing has been uploaded yet, callers get empty bytes and render initials.
class CompanyConfig {
  CompanyConfig._();
  static final CompanyConfig instance = CompanyConfig._();

  CompanyProfile profile = CompanyProfile();
  Directory? _dir;
  Uint8List? _logoCache;
  Uint8List? _signatureCache;

  /// Bumped whenever the branding caches are invalidated (profile loaded, new
  /// logo/signature imported). Widgets listen to this so an upload in the
  /// wizard repaints every logo in the app at once.
  final ValueNotifier<int> brandingRevision = ValueNotifier<int>(0);

  void _invalidateBranding() {
    _logoCache = null;
    _signatureCache = null;
    brandingRevision.value++;
  }

  /// Recommended logo upload spec, shown in the wizard and used on invoices
  /// (header + watermark are rendered from this same file).
  static const String logoSpec =
      'PNG with transparent background, square, 512×512 px minimum '
      '(1024×1024 recommended), max 1 MB.';

  bool get isSetupComplete => profile.setupComplete;

  /// The single authority on whether this install may talk to the network.
  ///
  /// A company that chose "Offline only" gets no cloud sync, no control-centre
  /// pairing, no relay and no portal calls — the choice has to mean something
  /// at runtime, not just in the wizard. Every cloud entry point consults this,
  /// so a new call site cannot silently bypass it.
  ///
  /// False before setup finishes too: nothing should phone home from a system
  /// that has not been configured yet.
  bool get cloudEnabled => profile.setupComplete && profile.usesCloud;

  /// Whether a control-centre (phone/desktop admin app) is part of this
  /// install. Offline-only companies do not have one — it exists to watch the
  /// system remotely, which requires the cloud.
  bool get controlCentreEnabled => cloudEnabled;

  /// Points the profile at a scratch directory so tests can exercise the
  /// branding import without touching the real user profile.
  @visibleForTesting
  void useProfileDirectory(Directory dir) {
    _dir = dir;
    profile = CompanyProfile();
    _invalidateBranding();
  }

  Future<Directory> _profileDir() async {
    if (_dir != null) return _dir!;
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'company'));
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    return dir;
  }

  File _profileFile(Directory dir) => File(p.join(dir.path, 'company_profile.json'));

  /// Load the saved profile. Returns true when a completed profile exists.
  Future<bool> load() async {
    try {
      final dir = await _profileDir();
      final f = _profileFile(dir);
      if (!await f.exists()) return false;
      profile = CompanyProfile.fromJson(jsonDecode(await f.readAsString()));
      _invalidateBranding();
      return profile.setupComplete;
    } catch (_) {
      return false;
    }
  }

  Future<void> save() async {
    final dir = await _profileDir();
    await _profileFile(dir)
        .writeAsString(const JsonEncoder.withIndent('  ').convert(profile.toJson()));
  }

  /// Copy an uploaded branding image into the profile dir and return its path.
  ///
  /// The destination filename carries a timestamp, and any previous file for
  /// the same [name] is deleted. Writing to a stable path (`logo.png`) is what
  /// used to break "Replace logo": `Image.file`/`FileImage` key Flutter's image
  /// cache on the path, so a replacement at the same path kept painting the old
  /// picture until restart. A fresh path is a fresh cache key.
  Future<String> importBrandingImage(String sourcePath, String name) async {
    final dir = await _profileDir();
    final branding = Directory(p.join(dir.path, 'branding'));
    if (!await branding.exists()) await branding.create(recursive: true);

    final ext = p.extension(sourcePath);
    final dest =
        p.join(branding.path, '${name}_${DateTime.now().millisecondsSinceEpoch}$ext');
    await File(sourcePath).copy(dest);

    await _removeSupersededBranding(branding, name, keep: dest);
    return dest;
  }

  /// Imports [sourcePath] as the company logo and points the profile at it.
  ///
  /// Copy, assign and cache-invalidate happen together on purpose: invalidating
  /// before `profile.logoPath` moves would let a listener re-read the *old*
  /// file and cache it again, which is the other half of a broken "Replace".
  Future<void> setLogoImage(String sourcePath) async {
    final saved = await importBrandingImage(sourcePath, 'logo');
    profile.logoPath = saved;
    _invalidateBranding();
    await logoBytes();
    brandingRevision.value++;
  }

  /// Imports [sourcePath] as the signature/stamp image. See [setLogoImage].
  Future<void> setSignatureImage(String sourcePath) async {
    final saved = await importBrandingImage(sourcePath, 'signature');
    profile.signatureImagePath = saved;
    _invalidateBranding();
    await signatureBytes();
    brandingRevision.value++;
  }

  /// Drops the company logo and falls back to the initials mark.
  Future<void> clearLogoImage() async {
    final dir = await _profileDir();
    final branding = Directory(p.join(dir.path, 'branding'));
    if (await branding.exists()) {
      await _removeSupersededBranding(branding, 'logo', keep: '');
    }
    profile.logoPath = '';
    _invalidateBranding();
  }

  /// Deletes older files for this branding slot so the profile dir does not
  /// grow with every replacement.
  Future<void> _removeSupersededBranding(
    Directory branding,
    String name, {
    required String keep,
  }) async {
    try {
      await for (final entity in branding.list(followLinks: false)) {
        if (entity is! File || entity.path == keep) continue;
        final base = p.basenameWithoutExtension(entity.path);
        // Matches both the new "logo_<stamp>" files and the legacy "logo".
        if (base == name || base.startsWith('${name}_')) {
          await entity.delete();
          await FileImage(entity).evict();
        }
      }
    } catch (_) {
      // A leftover file is harmless; never fail an upload over cleanup.
    }
  }

  /// Cached logo bytes for synchronous callers (flicker-free widget rebuilds).
  /// Empty until [logoBytes] has been awaited once.
  Uint8List get logoBytesSync => _logoCache ?? Uint8List(0);

  /// The company logo bytes, or empty when the company has not uploaded one.
  ///
  /// There is deliberately no bundled fallback image: shipping one company's
  /// artwork as the default is how the reference brand used to leak into every
  /// client's install. Callers render [initials] instead — see `CompanyLogo`.
  Future<Uint8List> logoBytes() async {
    if (_logoCache != null) return _logoCache!;
    if (profile.logoPath.isNotEmpty) {
      final f = File(profile.logoPath);
      if (await f.exists()) {
        _logoCache = await f.readAsBytes();
        return _logoCache!;
      }
    }
    return Uint8List(0);
  }

  /// Up to two initials from the company name, for the no-logo placeholder.
  String get initials {
    final words = profile.companyName
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '';
    return words.take(2).map((w) => w[0].toUpperCase()).join();
  }

  /// Cached signature/stamp bytes for synchronous PDF builders.
  /// Call [signatureBytes] first to warm the cache.
  Uint8List get signatureBytesSync => _signatureCache ?? Uint8List(0);

  /// Signature or stamp image bytes, empty when not set.
  Future<Uint8List> signatureBytes() async {
    if (_signatureCache != null) return _signatureCache!;
    if (profile.signatureImagePath.isNotEmpty) {
      final f = File(profile.signatureImagePath);
      if (await f.exists()) {
        _signatureCache = await f.readAsBytes();
        return _signatureCache!;
      }
    }
    return Uint8List(0);
  }

  /// Payload encoded when the invoice signature block is a QR code.
  String qrPayload() {
    if (profile.qrData.isNotEmpty) return profile.qrData;
    final s = profile;
    return [
      s.companyName,
      if (s.phone1.isNotEmpty) s.phone1,
      if (s.email.isNotEmpty) s.email,
      if (s.websiteDomain.isNotEmpty) s.websiteDomain,
    ].join(' | ');
  }

  /// Company-name validation used by the wizard: at least 4 characters and
  /// at most 10 words.
  static String? validateCompanyName(String? v) {
    final t = (v ?? '').trim();
    if (t.length < 4) return 'Company name must be at least 4 characters';
    if (t.split(RegExp(r'\s+')).length > 10) {
      return 'Company name must be at most 10 words';
    }
    return null;
  }

  /// Safe filename prefix derived from the company name
  /// (replaces the reference brand's hardcoded prefix on generated PDFs).
  String get fileSlug {
    final s = profile.companyName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '');
    return s.isEmpty ? 'Company' : s;
  }
}

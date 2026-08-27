import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// How the company runs its data layer.
enum OperationMode { offlineOnly, onlineOnly, both }

/// Company-selectable invoice layouts. One is active at a time.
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
  bool websiteEnabled;
  String websiteDomain;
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
  bool get hasOwnCloud =>
      usesCloud && cloudApiUrl.trim().isNotEmpty;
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
/// (logo, signature/stamp) everywhere the app needs the dealer's own branding
/// rather than a hardcoded one.
class CompanyConfig {
  CompanyConfig._();
  static final CompanyConfig instance = CompanyConfig._();

  CompanyProfile profile = CompanyProfile();
  Directory? _dir;
  Uint8List? _logoCache;
  Uint8List? _signatureCache;

  /// Recommended logo upload spec, shown in the wizard and used on invoices
  /// (header + watermark are rendered from this same file).
  static const String logoSpec =
      'PNG with transparent background, square, 512×512 px minimum '
      '(1024×1024 recommended), max 1 MB.';

  bool get isSetupComplete => profile.setupComplete;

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
      _logoCache = null;
      _signatureCache = null;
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
  Future<String> importBrandingImage(String sourcePath, String name) async {
    final dir = await _profileDir();
    final branding = Directory(p.join(dir.path, 'branding'));
    if (!await branding.exists()) await branding.create(recursive: true);
    final ext = p.extension(sourcePath);
    final dest = p.join(branding.path, '$name$ext');
    await File(sourcePath).copy(dest);
    _logoCache = null;
    _signatureCache = null;
    return dest;
  }

  /// Initials for the company, used as a neutral stand-in wherever the logo
  /// would go before one has been uploaded. Empty when the name is still blank.
  String get initials {
    final words = profile.companyName
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '';
    return words
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
  }

  /// The company's uploaded logo, or empty bytes when they have not uploaded
  /// one yet.
  ///
  /// Deliberately no bundled fallback: this repo ships no company's artwork,
  /// so falling back to an asset would stamp whichever logo happened to be in
  /// the build onto another company's invoices. Callers render their own
  /// neutral placeholder instead — see [CompanyLogo].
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

  /// Safe filename prefix derived from the company name, so a generated PDF
  /// is named after the dealer that issued it rather than any fixed brand.
  String get fileSlug {
    final s = profile.companyName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '');
    return s.isEmpty ? 'Company' : s;
  }
}

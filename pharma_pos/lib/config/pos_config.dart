import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'countries.dart';
import 'theye_storage.dart';
import '../models/models.dart' show SellingMode;

enum OperationMode { offlineOnly, onlineOnly, both }

enum ControlCenterChoice { phoneApp, desktopApp, both }

/// How often the tax return is filed. Yearly is the default in Uganda.
enum TaxPeriod { monthly, yearly }

/// Everything the Pharmacy POS setup questionnaire collects.
/// Same shell as the Car Sales System, but a POS terminal prints RECEIPTS,
/// not invoices — plus the barcode questions, the books/financial year, the
/// security centre and the tax registration block.
class PosProfile {
  String companyName;
  String tagline;
  String logoPath;
  String loginImagePath;
  OperationMode mode;
  String addressLine;
  String country;
  String city;
  // Contact details
  String phone1;
  String phone2; // mobile no.
  String taxNo;
  String email;
  String socialHandle;
  ControlCenterChoice controlCenter;
  bool websiteEnabled;
  String websiteDomain;
  // Books & financial year
  DateTime? financialYearGenesis;
  DateTime? booksYearGenesis;
  // Security centre — the Theye password guards company settings. If the
  // owner forgets it, only 7VoidLabs can reset it (portal.7void.uk).
  String theyePasswordHash;
  // Tax
  bool taxEnabled;
  String tin;
  String trn;
  DateTime? taxRegistrationDate;
  TaxPeriod taxPeriod;
  // VAT rate carved out of tax-inclusive receipts by the books engine.
  // 18% is the Uganda standard rate.
  double vatRate;
  // POS-specific
  bool barcodeLabelPrinter;
  bool barcodeScanner;
  /// Cash drawer / float count — only needed when a cashier handles money.
  bool cashDrawerEnabled;
  /// Purchase orders / supplier reorder workflow.
  bool purchaseOrdersEnabled;
  String receiptFooter;
  String currency;
  int defaultLowStockThreshold;
  /// Retail (units), wholesale (packs), or both at the till.
  SellingMode sellingMode;
  // Receipt delivery — SMTP for e-mail, Africa's Talking for SMS. Left blank
  // until the owner (or 7VoidLabs) fills them in under Settings.
  String smtpHost;
  int smtpPort;
  String smtpUsername;
  String smtpPassword;
  String smtpFromEmail;
  String smtpFromName;
  bool smtpSsl;
  String smsUsername; // Africa's Talking username ('sandbox' or the live one)
  String smsApiKey;
  String smsSenderId; // short code or alphanumeric sender
  // Branch — which shop this till is. All tills of one business sync to the
  // same Neon DB; the branch id namespaces this till's rows so the control
  // center can see each branch separately or all of them together.
  //
  // - [branchId] — stable opaque primary key (UUID on new installs).
  // - [branchCode] — short human slug (`kampala`, `main`).
  // - [branchName] — display label only.
  //
  // Backing fields stay nullable so a legacy / hot-reloaded / demo-seeded
  // profile that never wrote these keys cannot crash Settings with
  // `Null is not a subtype of String` on the synthetic getter (same pattern
  // as supermarket). Public getters always return a usable String.
  String? _branchId;
  String? _branchCode;
  String? _branchName;
  // Cloud (per-client Neon database, provisioned by 7VoidLabs)
  String neonDatabaseUrl;
  bool setupComplete;

  PosProfile({
    this.companyName = '',
    this.tagline = '',
    this.logoPath = '',
    this.loginImagePath = '',
    this.mode = OperationMode.offlineOnly,
    this.addressLine = '',
    this.country = 'Uganda',
    this.city = '',
    this.phone1 = '',
    this.phone2 = '',
    this.taxNo = '',
    this.email = '',
    this.socialHandle = '',
    this.controlCenter = ControlCenterChoice.desktopApp,
    this.websiteEnabled = false,
    this.websiteDomain = '',
    this.financialYearGenesis,
    this.booksYearGenesis,
    this.theyePasswordHash = '',
    this.taxEnabled = false,
    this.tin = '',
    this.trn = '',
    this.taxRegistrationDate,
    this.taxPeriod = TaxPeriod.yearly,
    this.vatRate = 18.0,
    this.barcodeLabelPrinter = false,
    this.barcodeScanner = false,
    // Pharmacy tills usually handle cash; POs are useful for restocking.
    this.cashDrawerEnabled = true,
    this.purchaseOrdersEnabled = true,
    this.receiptFooter = 'Thank you! Goods once sold are not returnable.',
    this.currency = 'UGX',
    this.defaultLowStockThreshold = 5,
    this.sellingMode = SellingMode.retail,
    this.smtpHost = '',
    this.smtpPort = 587,
    this.smtpUsername = '',
    this.smtpPassword = '',
    this.smtpFromEmail = '',
    this.smtpFromName = '',
    this.smtpSsl = false,
    this.smsUsername = '',
    this.smsApiKey = '',
    this.smsSenderId = '',
    String branchId = 'main',
    String branchCode = 'main',
    String branchName = 'Main Branch',
    this.neonDatabaseUrl = '',
    this.setupComplete = false,
  })  : _branchId = branchId,
        _branchCode = branchCode,
        _branchName = branchName;

  /// Stable primary key — never null; empty/missing becomes `main`.
  String get branchId {
    final v = (_branchId ?? '').trim();
    return v.isEmpty ? 'main' : v;
  }

  set branchId(String? value) => _branchId = value;

  /// Human slug — never null; falls back to [branchId] then `main`.
  String get branchCode {
    final raw = (_branchCode ?? '').trim();
    if (raw.isNotEmpty) {
      final code = PosConfig.normalizeBranchCode(raw);
      return code.isEmpty ? 'main' : code;
    }
    final fromId = PosConfig.normalizeBranchCode(branchId);
    return fromId.isEmpty ? 'main' : fromId;
  }

  set branchCode(String? value) => _branchCode = value;

  /// Display label — never null.
  String get branchName {
    final v = (_branchName ?? '').trim();
    return v.isEmpty ? 'Main Branch' : v;
  }

  set branchName(String? value) => _branchName = value;

  /// E-mail receipts are available once an SMTP host and a from-address exist.
  bool get emailConfigured =>
      smtpHost.trim().isNotEmpty && smtpFromEmail.trim().isNotEmpty;

  /// SMS receipts are available once the Africa's Talking credentials exist.
  bool get smsConfigured =>
      smsUsername.trim().isNotEmpty && smsApiKey.trim().isNotEmpty;

  bool get usesCloud => mode != OperationMode.offlineOnly;

  bool get hasTheyePassword => theyePasswordHash.isNotEmpty;

  bool checkTheyePassword(String plain) =>
      hasTheyePassword && hashTheyePassword(plain) == theyePasswordHash;

  void setTheyePassword(String plain) =>
      theyePasswordHash = plain.isEmpty ? '' : hashTheyePassword(plain);

  static String hashTheyePassword(String plain) =>
      sha256.convert(utf8.encode('theye::security::$plain')).toString();

  static String? _iso(DateTime? d) => d?.toIso8601String();
  static DateTime? _date(dynamic v) =>
      v == null ? null : DateTime.tryParse(v as String);

  Map<String, dynamic> toJson() => {
        'companyName': companyName,
        'tagline': tagline,
        'logoPath': logoPath,
        'loginImagePath': loginImagePath,
        'mode': mode.name,
        'addressLine': addressLine,
        'country': country,
        'city': city,
        'phone1': phone1,
        'phone2': phone2,
        'taxNo': taxNo,
        'email': email,
        'socialHandle': socialHandle,
        'controlCenter': controlCenter.name,
        'websiteEnabled': websiteEnabled,
        'websiteDomain': websiteDomain,
        'financialYearGenesis': _iso(financialYearGenesis),
        'booksYearGenesis': _iso(booksYearGenesis),
        'theyePasswordHash': theyePasswordHash,
        'taxEnabled': taxEnabled,
        'tin': tin,
        'trn': trn,
        'taxRegistrationDate': _iso(taxRegistrationDate),
        'taxPeriod': taxPeriod.name,
        'vatRate': vatRate,
        'barcodeLabelPrinter': barcodeLabelPrinter,
        'barcodeScanner': barcodeScanner,
        'cashDrawerEnabled': cashDrawerEnabled,
        'purchaseOrdersEnabled': purchaseOrdersEnabled,
        'receiptFooter': receiptFooter,
        'currency': currency,
        'defaultLowStockThreshold': defaultLowStockThreshold,
        'sellingMode': sellingMode.name,
        'smtpHost': smtpHost,
        'smtpPort': smtpPort,
        'smtpUsername': smtpUsername,
        'smtpPassword': smtpPassword,
        'smtpFromEmail': smtpFromEmail,
        'smtpFromName': smtpFromName,
        'smtpSsl': smtpSsl,
        'smsUsername': smsUsername,
        'smsApiKey': smsApiKey,
        'smsSenderId': smsSenderId,
        'branchId': branchId,
        'branchCode': branchCode,
        'branchName': branchName,
        'neonDatabaseUrl': neonDatabaseUrl,
        'setupComplete': setupComplete,
      };

  factory PosProfile.fromJson(Map<String, dynamic> j) {
    // Coerce non-strings / null (legacy demo seeds, partial JSON) to ''.
    String readStr(dynamic v) => v is String ? v.trim() : '';
    final rawId = readStr(j['branchId']);
    final rawCode = readStr(j['branchCode']);
    // Legacy: branchId held the short code. Prefer an explicit branchCode.
    final branchCode = PosConfig.normalizeBranchCode(
      rawCode.isNotEmpty ? rawCode : rawId,
    );
    final rawName = readStr(j['branchName']);
    return PosProfile(
      companyName: j['companyName'] ?? '',
      tagline: j['tagline'] ?? '',
      logoPath: j['logoPath'] ?? '',
      loginImagePath: j['loginImagePath'] ?? '',
      mode: OperationMode.values.firstWhere((m) => m.name == j['mode'],
          orElse: () => OperationMode.offlineOnly),
      addressLine: j['addressLine'] ?? '',
      country: j['country'] ?? 'Uganda',
      city: j['city'] ?? '',
      phone1: j['phone1'] ?? '',
      phone2: j['phone2'] ?? '',
      taxNo: j['taxNo'] ?? '',
      email: j['email'] ?? '',
      socialHandle: j['socialHandle'] ?? '',
      controlCenter: ControlCenterChoice.values.firstWhere(
          (c) => c.name == j['controlCenter'],
          orElse: () => ControlCenterChoice.desktopApp),
      websiteEnabled: j['websiteEnabled'] ?? false,
      websiteDomain: j['websiteDomain'] ?? '',
      financialYearGenesis: _date(j['financialYearGenesis']),
      booksYearGenesis: _date(j['booksYearGenesis']),
      theyePasswordHash: j['theyePasswordHash'] ?? '',
      taxEnabled: j['taxEnabled'] ?? false,
      tin: j['tin'] ?? '',
      trn: j['trn'] ?? '',
      taxRegistrationDate: _date(j['taxRegistrationDate']),
      taxPeriod: TaxPeriod.values.firstWhere((t) => t.name == j['taxPeriod'],
          orElse: () => TaxPeriod.yearly),
      vatRate: (j['vatRate'] as num?)?.toDouble() ?? 18.0,
      barcodeLabelPrinter: j['barcodeLabelPrinter'] ?? false,
      barcodeScanner: j['barcodeScanner'] ?? false,
      // Legacy profiles never had these keys — keep both modules on so
      // existing pharmacies do not lose sidebar tabs after an upgrade.
      cashDrawerEnabled: j['cashDrawerEnabled'] ?? true,
      purchaseOrdersEnabled: j['purchaseOrdersEnabled'] ?? true,
      receiptFooter: j['receiptFooter'] ??
          'Thank you! Goods once sold are not returnable.',
      currency: j['currency'] ?? 'UGX',
      defaultLowStockThreshold: j['defaultLowStockThreshold'] ?? 5,
      sellingMode: SellingMode.values.firstWhere(
          (m) => m.name == j['sellingMode'],
          orElse: () => SellingMode.retail),
      smtpHost: j['smtpHost'] ?? '',
      smtpPort: j['smtpPort'] ?? 587,
      smtpUsername: j['smtpUsername'] ?? '',
      smtpPassword: j['smtpPassword'] ?? '',
      smtpFromEmail: j['smtpFromEmail'] ?? '',
      smtpFromName: j['smtpFromName'] ?? '',
      smtpSsl: j['smtpSsl'] ?? false,
      smsUsername: j['smsUsername'] ?? '',
      smsApiKey: j['smsApiKey'] ?? '',
      smsSenderId: j['smsSenderId'] ?? '',
      branchId: rawId.isNotEmpty ? rawId : 'main',
      branchCode: branchCode.isEmpty ? 'main' : branchCode,
      branchName: rawName.isNotEmpty ? rawName : 'Main Branch',
      neonDatabaseUrl: j['neonDatabaseUrl'] ?? '',
      setupComplete: j['setupComplete'] ?? false,
    );
  }
}

class PosConfig {
  PosConfig._();
  static final PosConfig instance = PosConfig._();

  PosProfile profile = PosProfile();
  Directory? _dir;
  Uint8List? _logoCache;

  /// Bumped on [save] so the home shell can rebuild nav when feature flags
  /// change under Settings without a full app restart.
  final ValueNotifier<int> profileRevision = ValueNotifier(0);

  static const String logoSpec =
      'PNG with transparent background, square, 512×512 px minimum, max 1 MB.';

  static final RegExp branchCodePattern =
      RegExp(r'^[a-z0-9][a-z0-9_-]{0,31}$');

  Future<Directory> _profileDir() async {
    if (_dir != null) return _dir!;
    _dir = await TheyeStorage.company();
    return _dir!;
  }

  /// Selecting a country picks the currency by itself — the buyer never types
  /// a currency code.
  void applyCountry(String countryName) {
    profile.country = countryName;
    final c = countryByName(countryName);
    if (c == null) return;
    profile.currency = c.currencyCode;
    if (!c.cities.contains(profile.city)) profile.city = '';
  }

  String get currencySymbol =>
      countryByName(profile.country)?.currencySymbol ?? profile.currency;

  Future<bool> load() async {
    try {
      final dir = await _profileDir();
      final f = File(p.join(dir.path, 'pos_profile.json'));
      if (!await f.exists()) return false;
      profile = PosProfile.fromJson(jsonDecode(await f.readAsString()));
      _logoCache = null;
      // The profile stores absolute image paths; after the data folder moves
      // they point at the old location, so re-anchor them here.
      profile.logoPath = await _reanchor(profile.logoPath, dir);
      profile.loginImagePath = await _reanchor(profile.loginImagePath, dir);
      ensureBranchIdentity(profile);
      return profile.setupComplete;
    } catch (_) {
      return false;
    }
  }

  /// Point a stored image path at the same file name inside [dir] when the
  /// original path no longer exists.
  Future<String> _reanchor(String stored, Directory dir) async {
    if (stored.isEmpty || await File(stored).exists()) return stored;
    final moved = File(p.join(dir.path, p.basename(stored)));
    return await moved.exists() ? moved.path : '';
  }

  Future<void> save() async {
    final dir = await _profileDir();
    await File(p.join(dir.path, 'pos_profile.json')).writeAsString(
        const JsonEncoder.withIndent('  ').convert(profile.toJson()));
    profileRevision.value++;
  }

  Future<String> importLogo(String sourcePath) async {
    final dir = await _profileDir();
    final dest = p.join(dir.path, 'logo${p.extension(sourcePath)}');
    final destFile = File(dest);
    if (await destFile.exists()) {
      await destFile.delete();
    }
    await File(sourcePath).copy(dest);
    _logoCache = null;
    return dest;
  }

  Future<String> importLoginImage(String sourcePath) async {
    final dir = await _profileDir();
    final dest = p.join(dir.path, 'login_image${p.extension(sourcePath)}');
    final destFile = File(dest);
    if (await destFile.exists()) {
      await destFile.delete();
    }
    await File(sourcePath).copy(dest);
    return dest;
  }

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

  Future<Uint8List> loginImageBytes() async {
    if (profile.loginImagePath.isNotEmpty) {
      final f = File(profile.loginImagePath);
      if (await f.exists()) {
        return await f.readAsBytes();
      }
    }
    return Uint8List(0);
  }

  static String? validateCompanyName(String? v) {
    final t = (v ?? '').trim();
    if (t.length < 4) return 'Company name must be at least 4 characters';
    if (t.split(RegExp(r'\s+')).length > 10) {
      return 'Company name must be at most 10 words';
    }
    return null;
  }

  static String normalizeBranchCode(String raw) {
    return raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), '-')
        .replaceAll(RegExp(r'[^a-z0-9_-]'), '')
        .replaceAll(RegExp(r'-{2,}'), '-');
  }

  static String? validateBranchCode(String? v) {
    final t = normalizeBranchCode(v ?? '');
    if (t.isEmpty) return 'Branch code is required';
    if (!branchCodePattern.hasMatch(t)) {
      return 'Use lowercase letters, numbers, hyphens or underscores (max 32)';
    }
    return null;
  }

  static String? validateBranchName(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Branch name is required';
    if (t.length > 80) return 'Branch name must be at most 80 characters';
    return null;
  }

  static String? validateCurrency(String? v) {
    final t = (v ?? '').trim().toUpperCase();
    if (t.isEmpty) return 'Currency is required';
    if (t.length < 3 || t.length > 8) {
      return 'Use a short currency code (e.g. UGX, USD)';
    }
    return null;
  }

  static String? validateVatRate(String? v) {
    final n = double.tryParse((v ?? '').trim());
    if (n == null) return 'Enter a VAT rate';
    if (n < 0 || n >= 100) return 'VAT rate must be between 0 and 99.99';
    return null;
  }

  static String? validateLowStockThreshold(String? v) {
    final n = int.tryParse((v ?? '').trim());
    if (n == null) return 'Enter a whole number';
    if (n < 0 || n > 999999) return 'Threshold out of range';
    return null;
  }

  /// Opaque branch primary key for new installs / explicit regeneration.
  static String newBranchId() {
    final r = Random.secure();
    String hex(int bytes) => List.generate(
      bytes,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return '${hex(4)}-${hex(2)}-${hex(2)}-${hex(2)}-${hex(6)}';
  }

  /// Normalize branch fields. When [mintIdIfLegacyDefault] is true (first-run
  /// finish), replace the placeholder `main` id with a fresh UUID.
  static void ensureBranchIdentity(
    PosProfile p, {
    bool mintIdIfLegacyDefault = false,
  }) {
    // Getters coalesce null → usable strings; write normalized values back so
    // the next save heals legacy profiles that never had branch keys.
    var code = normalizeBranchCode(
      p.branchCode.isNotEmpty ? p.branchCode : p.branchId,
    );
    if (code.isEmpty) code = 'main';
    p.branchCode = code;
    p.branchName = p.branchName.trim().isEmpty
        ? 'Main Branch'
        : p.branchName.trim();
    var id = p.branchId.trim();
    if (id.isEmpty) {
      id = newBranchId();
    } else if (mintIdIfLegacyDefault && id == 'main') {
      id = newBranchId();
    }
    p.branchId = id;
  }

  /// Apply a validated subset of setup-wizard fields (Settings overrides).
  /// Returns an error message, or null on success. Does not save to disk.
  static String? applySetupOverrides(
    PosProfile p, {
    required String companyName,
    required String tagline,
    required String addressLine,
    required String phone1,
    required String phone2,
    required String email,
    required String receiptFooter,
    required String currency,
    required bool taxEnabled,
    required String vatRateText,
    required String tin,
    required String trn,
    required bool barcodeLabelPrinter,
    required bool barcodeScanner,
    required bool cashDrawerEnabled,
    required bool purchaseOrdersEnabled,
    required String lowStockText,
    required String branchCode,
    required String branchName,
    required OperationMode mode,
    required SellingMode sellingMode,
    required ControlCenterChoice controlCenter,
    required bool websiteEnabled,
    required String websiteDomain,
  }) {
    final nameErr = validateCompanyName(companyName);
    if (nameErr != null) return nameErr;
    final curErr = validateCurrency(currency);
    if (curErr != null) return curErr;
    final codeErr = validateBranchCode(branchCode);
    if (codeErr != null) return codeErr;
    final branchNameErr = validateBranchName(branchName);
    if (branchNameErr != null) return branchNameErr;
    final stockErr = validateLowStockThreshold(lowStockText);
    if (stockErr != null) return stockErr;
    if (phone1.trim().isEmpty) return 'Phone is required';
    if (taxEnabled) {
      if (tin.trim().isEmpty) {
        return 'Enter your TIN — it must appear on a VAT receipt.';
      }
      final vatErr = validateVatRate(vatRateText);
      if (vatErr != null) return vatErr;
    }
    if (websiteEnabled && websiteDomain.trim().isEmpty) {
      return 'Enter the domain name, or turn website off.';
    }

    p.companyName = companyName.trim();
    p.tagline = tagline.trim();
    p.addressLine = addressLine.trim();
    p.phone1 = phone1.trim();
    p.phone2 = phone2.trim();
    p.email = email.trim();
    p.receiptFooter = receiptFooter.trim().isEmpty
        ? 'Thank you! Goods once sold are not returnable.'
        : receiptFooter.trim();
    p.currency = currency.trim().toUpperCase();
    p.taxEnabled = taxEnabled;
    p.vatRate = taxEnabled
        ? (double.tryParse(vatRateText.trim()) ?? 18.0)
        : p.vatRate;
    p.tin = tin.trim();
    p.trn = trn.trim();
    p.barcodeLabelPrinter = barcodeLabelPrinter;
    p.barcodeScanner = barcodeScanner;
    p.cashDrawerEnabled = cashDrawerEnabled;
    p.purchaseOrdersEnabled = purchaseOrdersEnabled;
    p.defaultLowStockThreshold = int.parse(lowStockText.trim());
    p.branchCode = normalizeBranchCode(branchCode);
    p.branchName = branchName.trim();
    p.mode = mode;
    p.sellingMode = sellingMode;
    p.controlCenter = controlCenter;
    p.websiteEnabled = websiteEnabled;
    p.websiteDomain = websiteDomain.trim();
    ensureBranchIdentity(p);
    return null;
  }

  /// Test helper — clears in-memory profile and cached paths.
  void resetForTesting() {
    profile = PosProfile();
    _dir = null;
    _logoCache = null;
    profileRevision.value = 0;
  }
}

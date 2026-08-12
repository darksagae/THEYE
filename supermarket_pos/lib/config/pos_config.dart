import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'theye_storage.dart';

enum OperationMode { offlineOnly, onlineOnly, both }

enum ControlCenterChoice { phoneApp, desktopApp, both }

/// Everything the Supermarket POS setup questionnaire collects.
/// Same shell as the Car Sales System, but a POS terminal prints RECEIPTS,
/// not invoices — plus the barcode questions.
///
/// ## Branch identity (control-panel sync contract)
///
/// Branch is the primary multi-branch key for a future admin control panel.
/// Persistence is this profile JSON (`pos_profile.json` under the company
/// folder). Do not invent a parallel branch table until sync lands.
///
/// Uniqueness (per business / Neon DB), enforced later by the control panel:
/// - [branchId] — stable opaque primary key. Generated once; do not change
///   casually. Control-panel rows and till namespaces key off this.
/// - [branchCode] — short unique human slug (`kampala`, `main`). Unique
///   within the business alongside [branchId]. Safe to show in admin UIs.
/// - [branchName] — editable display label only; never used as a join key.
///
/// Legacy profiles may have [branchId] equal to the old short code (e.g.
/// `main`). New installs separate UUID [branchId] from [branchCode].
class PosProfile {
  String companyName;
  String tagline;
  String logoPath;
  String loginImagePath;
  OperationMode mode;
  String addressLine;
  String phone1;
  String phone2;
  String email;
  String socialHandle;
  ControlCenterChoice controlCenter;
  bool websiteEnabled;
  String websiteDomain;
  // Tax — VAT split out of tax-inclusive receipts by the books engine.
  bool taxEnabled;
  double vatRate; // 18% is the Uganda standard rate.
  // Tax identity. Only printed on a receipt when tax is switched on AND the
  // number was actually entered — a non-VAT shop's receipt shows nothing.
  String tin;
  String trn;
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
  // Receipt delivery — SMTP for e-mail, Africa's Talking for SMS.
  String smtpHost;
  int smtpPort;
  String smtpUsername;
  String smtpPassword;
  String smtpFromEmail;
  String smtpFromName;
  bool smtpSsl;
  String smsUsername;
  String smsApiKey;
  String smsSenderId;
  // Cloud (per-client Neon database, provisioned by 7VoidLabs)
  String neonDatabaseUrl;
  /// Backing stores are nullable so hot-reload / legacy JSON / demo seeds
  /// that omit branch fields never crash Settings when the getter runs.
  String? _branchId;
  String? _branchCode;
  String? _branchName;
  bool setupComplete;

  PosProfile({
    this.companyName = '',
    this.tagline = '',
    this.logoPath = '',
    this.loginImagePath = '',
    this.mode = OperationMode.offlineOnly,
    this.addressLine = '',
    this.phone1 = '',
    this.phone2 = '',
    this.email = '',
    this.socialHandle = '',
    this.controlCenter = ControlCenterChoice.desktopApp,
    this.websiteEnabled = false,
    this.websiteDomain = '',
    this.taxEnabled = false,
    this.vatRate = 18.0,
    this.tin = '',
    this.trn = '',
    this.barcodeLabelPrinter = false,
    this.barcodeScanner = false,
    this.cashDrawerEnabled = true,
    this.purchaseOrdersEnabled = true,
    this.receiptFooter = 'Thank you! Goods once sold are not returnable.',
    this.currency = 'UGX',
    this.defaultLowStockThreshold = 5,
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
    this.neonDatabaseUrl = '',
    String branchId = 'main',
    String branchCode = 'main',
    String branchName = 'Main Branch',
    this.setupComplete = false,
  })  : _branchId = branchId,
        _branchCode = branchCode,
        _branchName = branchName;

  bool get usesCloud => mode != OperationMode.offlineOnly;

  bool get emailConfigured =>
      smtpHost.trim().isNotEmpty && smtpFromEmail.trim().isNotEmpty;

  bool get smsConfigured =>
      smsUsername.trim().isNotEmpty && smsApiKey.trim().isNotEmpty;

  /// Stable primary key for multi-branch sync. Never throws on null/empty.
  String get branchId {
    final v = _branchId?.trim() ?? '';
    if (v.isNotEmpty) return v;
    _branchId = 'main';
    return 'main';
  }

  set branchId(String value) => _branchId = value;

  /// Short unique code within the business. Never throws on null/empty.
  String get branchCode {
    final raw = _branchCode?.trim() ?? '';
    if (raw.isNotEmpty) {
      final n = PosConfig.normalizeBranchCode(raw);
      if (n.isNotEmpty) return n;
    }
    final fromId = PosConfig.normalizeBranchCode(_branchId?.trim() ?? '');
    if (fromId.isNotEmpty) {
      _branchCode = fromId;
      return fromId;
    }
    _branchCode = 'main';
    return 'main';
  }

  set branchCode(String value) => _branchCode = value;

  /// Display name only. Never throws on null/empty.
  String get branchName {
    final v = _branchName?.trim() ?? '';
    if (v.isNotEmpty) return v;
    _branchName = 'Main Branch';
    return 'Main Branch';
  }

  set branchName(String value) => _branchName = value;

  /// Test helper — simulates a live profile that never received branch fields.
  void debugClearBranchIdentity() {
    _branchId = null;
    _branchCode = null;
    _branchName = null;
  }

  Map<String, dynamic> toJson() => {
    'companyName': companyName,
    'tagline': tagline,
    'logoPath': logoPath,
    'loginImagePath': loginImagePath,
    'mode': mode.name,
    'addressLine': addressLine,
    'phone1': phone1,
    'phone2': phone2,
    'email': email,
    'socialHandle': socialHandle,
    'controlCenter': controlCenter.name,
    'websiteEnabled': websiteEnabled,
    'websiteDomain': websiteDomain,
    'taxEnabled': taxEnabled,
    'vatRate': vatRate,
    'tin': tin,
    'trn': trn,
    'barcodeLabelPrinter': barcodeLabelPrinter,
    'barcodeScanner': barcodeScanner,
    'cashDrawerEnabled': cashDrawerEnabled,
    'purchaseOrdersEnabled': purchaseOrdersEnabled,
    'receiptFooter': receiptFooter,
    'currency': currency,
    'defaultLowStockThreshold': defaultLowStockThreshold,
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
    'neonDatabaseUrl': neonDatabaseUrl,
    'branchId': branchId,
    'branchCode': branchCode,
    'branchName': branchName,
    'setupComplete': setupComplete,
  };

  factory PosProfile.fromJson(Map<String, dynamic> j) {
    // An older profile has no branch — it is the one and only shop, so it
    // reads back as 'main' rather than an empty id the cloud would reject.
    final rawId = (j['branchId'] is String)
        ? (j['branchId'] as String).trim()
        : '';
    final branchId = rawId.isNotEmpty ? rawId : 'main';
    final rawCode = (j['branchCode'] is String)
        ? (j['branchCode'] as String).trim()
        : '';
    // Legacy: branchId held the short code. Prefer an explicit branchCode,
    // otherwise reuse the id so uniqueness keys stay stable across upgrades.
    final branchCode = PosConfig.normalizeBranchCode(
      rawCode.isNotEmpty ? rawCode : branchId,
    );
    final rawName = (j['branchName'] is String)
        ? (j['branchName'] as String).trim()
        : '';
    return PosProfile(
      companyName: j['companyName'] ?? '',
      tagline: j['tagline'] ?? '',
      logoPath: j['logoPath'] ?? '',
      loginImagePath: j['loginImagePath'] ?? '',
      mode: OperationMode.values.firstWhere(
        (m) => m.name == j['mode'],
        orElse: () => OperationMode.offlineOnly,
      ),
      addressLine: j['addressLine'] ?? '',
      phone1: j['phone1'] ?? '',
      phone2: j['phone2'] ?? '',
      email: j['email'] ?? '',
      socialHandle: j['socialHandle'] ?? '',
      controlCenter: ControlCenterChoice.values.firstWhere(
        (c) => c.name == j['controlCenter'],
        orElse: () => ControlCenterChoice.desktopApp,
      ),
      websiteEnabled: j['websiteEnabled'] ?? false,
      websiteDomain: j['websiteDomain'] ?? '',
      taxEnabled: j['taxEnabled'] ?? false,
      vatRate: (j['vatRate'] as num?)?.toDouble() ?? 18.0,
      tin: j['tin'] ?? '',
      trn: j['trn'] ?? '',
      barcodeLabelPrinter: j['barcodeLabelPrinter'] ?? false,
      barcodeScanner: j['barcodeScanner'] ?? false,
      // Legacy profiles never had these keys — keep both modules on so
      // existing shops do not lose sidebar tabs after an upgrade.
      cashDrawerEnabled: j['cashDrawerEnabled'] ?? true,
      purchaseOrdersEnabled: j['purchaseOrdersEnabled'] ?? true,
      receiptFooter:
          j['receiptFooter'] ?? 'Thank you! Goods once sold are not returnable.',
      currency: j['currency'] ?? 'UGX',
      defaultLowStockThreshold: j['defaultLowStockThreshold'] ?? 5,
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
      neonDatabaseUrl: j['neonDatabaseUrl'] ?? '',
      branchId: branchId,
      branchCode: branchCode.isEmpty ? 'main' : branchCode,
      branchName: rawName.isNotEmpty ? rawName : 'Main Branch',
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
  /// Bumped on [save] so Home can rebuild nav when optional modules change.
  final ValueNotifier<int> profileRevision = ValueNotifier(0);

  static const String logoSpec =
      'PNG with transparent background, square, 512×512 px minimum, max 1 MB.';

  /// Lowercase slug: letters, digits, hyphen, underscore; max 32 chars.
  static final RegExp branchCodePattern = RegExp(r'^[a-z0-9][a-z0-9_-]{0,31}$');

  Future<Directory> _profileDir() async {
    if (_dir != null) return _dir!;
    _dir = await TheyeStorage.company();
    return _dir!;
  }

  Future<bool> load() async {
    try {
      final dir = await _profileDir();
      final f = File(p.join(dir.path, 'pos_profile.json'));
      if (!await f.exists()) return false;
      profile = PosProfile.fromJson(jsonDecode(await f.readAsString()));
      ensureBranchIdentity(profile);
      _logoCache = null;
      // The profile stores absolute image paths; after the data folder moves
      // they point at the old location, so re-anchor them here.
      profile.logoPath = await _reanchor(profile.logoPath, dir);
      profile.loginImagePath = await _reanchor(profile.loginImagePath, dir);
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
    ensureBranchIdentity(profile);
    final dir = await _profileDir();
    await File(p.join(dir.path, 'pos_profile.json')).writeAsString(
      const JsonEncoder.withIndent('  ').convert(profile.toJson()),
    );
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
    // UUID-shaped, not RFC-strict — stable opaque key for control-panel sync.
    return '${hex(4)}-${hex(2)}-${hex(2)}-${hex(2)}-${hex(6)}';
  }

  /// Normalize branch fields. When [mintIdIfLegacyDefault] is true (first-run
  /// finish), replace the placeholder `main` id with a fresh UUID so each
  /// till has a unique primary key while keeping [branchCode] human-readable.
  static void ensureBranchIdentity(
    PosProfile p, {
    bool mintIdIfLegacyDefault = false,
  }) {
    // Read through safe getters first so null/empty slots coalesce without
    // throwing, then write normalized values back.
    var code = normalizeBranchCode(p.branchCode);
    if (code.isEmpty) code = 'main';
    p.branchCode = code;
    final name = p.branchName.trim();
    p.branchName = name.isEmpty ? 'Main Branch' : name;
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

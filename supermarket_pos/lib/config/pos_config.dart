import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'theye_storage.dart';

enum OperationMode { offlineOnly, onlineOnly, both }

enum ControlCenterChoice { phoneApp, desktopApp, both }

/// Everything the Retail POS setup questionnaire collects.
/// Same shell as the Car Sales System, but a POS terminal prints RECEIPTS,
/// not invoices — plus the barcode questions.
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
  String receiptFooter;
  /// Which of the twenty receipt designs this shop prints.
  ///
  /// Stored by name rather than by index so that adding a design, or removing
  /// one, cannot silently change what an existing shop prints.
  String receiptFormat;
  String currency;
  int defaultLowStockThreshold;
  // Cloud (per-client Neon database, provisioned by 7VoidLabs)
  String neonDatabaseUrl;
  /// The company's portal, e.g. `https://acme.7void.uk`. An address, not a
  /// credential.
  ///
  /// `neonDatabaseUrl` above is what this replaces: a Postgres connection
  /// string embedding a password that could read and drop the whole cloud
  /// database, kept in plain text on a machine on a shop counter. It is still
  /// parsed so an older profile loads, and deliberately never written back —
  /// the first save after an update is what gets rid of it.
  String portalUrl;

  /// What this machine got when it bound, and who it says it is.
  String cloudToken;
  String machineId;
  // Branch — which shop this till is. All tills of one business sync to the
  // same Neon DB; the branch id namespaces this till's rows so the control
  // center can see each branch separately or all of them together.
  String branchId;
  String branchName;
  /// Which trade this shop is in; see `TradeProfile` in theye_pos.
  ///
  /// One retail product serves a supermarket, a hardware shop, a boutique and
  /// a mall tenant, because what differs between them is wording, which
  /// optional fields appear, and the starting categories -- never the schema.
  String trade;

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
    this.receiptFooter = 'Thank you! Goods once sold are not returnable.',
    this.receiptFormat = 'classicRoll',
    this.currency = 'UGX',
    this.defaultLowStockThreshold = 5,
    this.neonDatabaseUrl = '',
    this.portalUrl = '',
    this.cloudToken = '',
    this.machineId = '',
    this.branchId = 'main',
    this.branchName = 'Main Branch',
    this.trade = 'groceries',
    this.setupComplete = false,
  });

  bool get usesCloud => mode != OperationMode.offlineOnly;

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
        'receiptFooter': receiptFooter,
        'receiptFormat': receiptFormat,
        'currency': currency,
        'defaultLowStockThreshold': defaultLowStockThreshold,
        'portalUrl': portalUrl,
    'cloudToken': cloudToken,
    'machineId': machineId,
        'branchId': branchId,
        'branchName': branchName,
        'trade': trade,
        'setupComplete': setupComplete,
      };

  factory PosProfile.fromJson(Map<String, dynamic> j) => PosProfile(
        companyName: j['companyName'] ?? '',
        tagline: j['tagline'] ?? '',
        logoPath: j['logoPath'] ?? '',
        loginImagePath: j['loginImagePath'] ?? '',
        mode: OperationMode.values.firstWhere((m) => m.name == j['mode'],
            orElse: () => OperationMode.offlineOnly),
        addressLine: j['addressLine'] ?? '',
        phone1: j['phone1'] ?? '',
        phone2: j['phone2'] ?? '',
        email: j['email'] ?? '',
        socialHandle: j['socialHandle'] ?? '',
        controlCenter: ControlCenterChoice.values.firstWhere(
            (c) => c.name == j['controlCenter'],
            orElse: () => ControlCenterChoice.desktopApp),
        websiteEnabled: j['websiteEnabled'] ?? false,
        websiteDomain: j['websiteDomain'] ?? '',
        taxEnabled: j['taxEnabled'] ?? false,
        vatRate: (j['vatRate'] as num?)?.toDouble() ?? 18.0,
        tin: j['tin'] ?? '',
        trn: j['trn'] ?? '',
        barcodeLabelPrinter: j['barcodeLabelPrinter'] ?? false,
        barcodeScanner: j['barcodeScanner'] ?? false,
        receiptFooter:
            j['receiptFooter'] ?? 'Thank you! Goods once sold are not returnable.',
        receiptFormat: (j['receiptFormat'] ?? 'classicRoll') as String,
        currency: j['currency'] ?? 'UGX',
        defaultLowStockThreshold: j['defaultLowStockThreshold'] ?? 5,
        portalUrl: j['portalUrl'] ?? '',
    cloudToken: j['cloudToken'] ?? '',
    machineId: j['machineId'] ?? '',
        // An older profile has no branch — it is the one and only shop, so it
        // reads back as 'main' rather than an empty id the cloud would reject.
        branchId: (j['branchId'] is String &&
                (j['branchId'] as String).trim().isNotEmpty)
            ? (j['branchId'] as String).trim()
            : 'main',
        branchName: (j['branchName'] is String &&
                (j['branchName'] as String).trim().isNotEmpty)
            ? (j['branchName'] as String).trim()
            : 'Main Branch',
        // Absent on every shop set up before this existed. They are
        // supermarkets, which is what this product was, so nothing about a
        // till already trading changes.
        trade: j['trade'] ?? 'groceries',
        setupComplete: j['setupComplete'] ?? false,
      );
}

class PosConfig {
  PosConfig._();
  static final PosConfig instance = PosConfig._();

  PosProfile profile = PosProfile();
  Directory? _dir;
  Uint8List? _logoCache;

  static const String logoSpec =
      'PNG with transparent background, square, 512×512 px minimum, max 1 MB.';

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
    final dir = await _profileDir();
    await File(p.join(dir.path, 'pos_profile.json')).writeAsString(
        const JsonEncoder.withIndent('  ').convert(profile.toJson()));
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
}

/// How to reach 7VoidLabs when the software itself is the problem.
///
/// A deliberate copy of `TheyeSupport` in `shared/theye_pos`. This product
/// predates that package and does not depend on it; pulling the whole shared
/// till skeleton into a trading system to import one string would be a far
/// bigger change than the string is worth. If this product is ever migrated,
/// delete this and import the shared one.
class TheyeSupport {
  TheyeSupport._();

  static const String email = 'support@7void.uk';
  static const String whatsApp = '+256704440740';
  static const String storeUrl = 'https://theye.7void.uk';
}

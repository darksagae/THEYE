import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'countries.dart';
import 'theye_storage.dart';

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
  // owner forgets it, only 7VoidLabs can reset it (portal.theye.7void.uk).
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
  String receiptFooter;
  /// Which of the twenty receipt designs this shop prints.
  ///
  /// Stored by name rather than by index so that adding a design, or removing
  /// one, cannot silently change what an existing shop prints.
  String receiptFormat;
  String currency;
  int defaultLowStockThreshold;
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
  String branchId;
  String branchName;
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
    this.receiptFooter = 'Thank you! Goods once sold are not returnable.',
    this.receiptFormat = 'classicRoll',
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
    this.branchId = 'main',
    this.branchName = 'Main Branch',
    this.neonDatabaseUrl = '',
    this.portalUrl = '',
    this.cloudToken = '',
    this.machineId = '',
    this.setupComplete = false,
  });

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
        'receiptFooter': receiptFooter,
        'receiptFormat': receiptFormat,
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
        'branchId': branchId,
        'branchName': branchName,
        'portalUrl': portalUrl,
    'cloudToken': cloudToken,
    'machineId': machineId,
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
        receiptFooter:
            j['receiptFooter'] ?? 'Thank you! Goods once sold are not returnable.',
        receiptFormat: (j['receiptFormat'] ?? 'classicRoll') as String,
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
        // The ?? only guarded the emptiness *check*, not the value taken: with
        // no branchId in the JSON the test came out false and the else branch
        // handed back the null it had just defaulted away from, which is a
        // TypeError into a non-nullable String. Any profile written before
        // this field existed therefore threw on load, and PosConfig.load
        // catches only FormatException, so it threw all the way out.
        branchId: switch ((j['branchId'] ?? '').toString().trim()) {
          '' => 'main',
          final b => b,
        },
        branchName: j['branchName'] ?? 'Main Branch',
        portalUrl: j['portalUrl'] ?? '',
    cloudToken: j['cloudToken'] ?? '',
    machineId: j['machineId'] ?? '',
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

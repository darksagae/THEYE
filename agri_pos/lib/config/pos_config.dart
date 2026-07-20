import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum OperationMode { offlineOnly, onlineOnly, both }

enum ControlCenterChoice { phoneApp, desktopApp, both }

/// Everything the Agri POS setup questionnaire collects.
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
  // POS-specific
  bool barcodeLabelPrinter;
  bool barcodeScanner;
  String receiptFooter;
  String currency;
  int defaultLowStockThreshold;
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
    this.phone1 = '',
    this.phone2 = '',
    this.email = '',
    this.socialHandle = '',
    this.controlCenter = ControlCenterChoice.desktopApp,
    this.websiteEnabled = false,
    this.websiteDomain = '',
    this.barcodeLabelPrinter = false,
    this.barcodeScanner = false,
    this.receiptFooter = 'Thank you! Goods once sold are not returnable.',
    this.currency = 'UGX',
    this.defaultLowStockThreshold = 5,
    this.neonDatabaseUrl = '',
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
        'barcodeLabelPrinter': barcodeLabelPrinter,
        'barcodeScanner': barcodeScanner,
        'receiptFooter': receiptFooter,
        'currency': currency,
        'defaultLowStockThreshold': defaultLowStockThreshold,
        'neonDatabaseUrl': neonDatabaseUrl,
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
        barcodeLabelPrinter: j['barcodeLabelPrinter'] ?? false,
        barcodeScanner: j['barcodeScanner'] ?? false,
        receiptFooter:
            j['receiptFooter'] ?? 'Thank you! Goods once sold are not returnable.',
        currency: j['currency'] ?? 'UGX',
        defaultLowStockThreshold: j['defaultLowStockThreshold'] ?? 5,
        neonDatabaseUrl: j['neonDatabaseUrl'] ?? '',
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
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'company'));
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    return dir;
  }

  Future<bool> load() async {
    try {
      final dir = await _profileDir();
      final f = File(p.join(dir.path, 'pos_profile.json'));
      if (!await f.exists()) return false;
      profile = PosProfile.fromJson(jsonDecode(await f.readAsString()));
      _logoCache = null;
      return profile.setupComplete;
    } catch (_) {
      return false;
    }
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

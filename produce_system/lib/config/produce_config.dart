import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum OperationMode { offlineOnly, onlineOnly, both }

enum ControlCenterChoice { phoneApp, desktopApp, both }

/// How the produce business is staffed: many owners run everything alone,
/// so account separation is optional.
enum StaffingMode { ownerOnly, managerAndStaff }

class ProduceProfile {
  String companyName;
  String logoPath;
  String loginImagePath;
  OperationMode mode;
  String addressLine;
  String phone1;
  String email;
  ControlCenterChoice controlCenter;
  bool websiteEnabled;
  String websiteDomain;
  StaffingMode staffing;
  // Worker pay rules: bags under the threshold pay the lower rate.
  // Editable because these rates change over time.
  double bagThresholdKg;
  double payBelowThreshold;
  double payAtOrAboveThreshold;

  /// Labour charged per bag on a Point of Entry sheet, deducted from the
  /// seller's cash. Flat, unlike the truck pay rule above: the POE sheets
  /// charge every bag the same whatever it weighs.
  double poeLaborPerBag;
  String currency;
  String neonDatabaseUrl;
  /// The company's portal, e.g. `https://acme.7void.uk`. An address, not a
  /// credential.
  ///
  /// `neonDatabaseUrl` above is what this replaces: a Postgres connection
  /// string embedding a password that could read and drop the whole cloud
  /// database, kept in plain text on a machine in a yard office. It is still
  /// parsed so an older profile loads, and deliberately never written back —
  /// the first save after an update is what gets rid of it.
  String portalUrl;

  /// What this machine got when it bound, and who it says it is.
  String cloudToken;
  String machineId;

  /// Which yard this install is, inside the company's cloud database.
  ///
  /// Every mirrored row carries it, so two yards sharing one cloud database sit
  /// side by side without colliding. Empty is read as `main`, which is what a
  /// single-yard company gets without being asked.
  String branchId;
  String branchName;

  /// Whether this install mirrors to the cloud at all.
  bool get usesCloud => mode != OperationMode.offlineOnly;

  bool setupComplete;

  ProduceProfile({
    this.companyName = '',
    this.logoPath = '',
    this.loginImagePath = '',
    this.mode = OperationMode.offlineOnly,
    this.addressLine = '',
    this.phone1 = '',
    this.email = '',
    this.controlCenter = ControlCenterChoice.desktopApp,
    this.websiteEnabled = false,
    this.websiteDomain = '',
    this.staffing = StaffingMode.ownerOnly,
    this.bagThresholdKg = 150,
    this.payBelowThreshold = 1000,
    this.payAtOrAboveThreshold = 1500,
    this.poeLaborPerBag = 1500,
    this.currency = 'UGX',
    this.neonDatabaseUrl = '',
    this.portalUrl = '',
    this.cloudToken = '',
    this.machineId = '',
    this.branchId = 'main',
    this.branchName = 'Main Yard',
    this.setupComplete = false,
  });

  /// Worker pay for one bag of the given weight.
  double payForBag(double kg) =>
      kg < bagThresholdKg ? payBelowThreshold : payAtOrAboveThreshold;

  Map<String, dynamic> toJson() => {
        'companyName': companyName,
        'logoPath': logoPath,
        'loginImagePath': loginImagePath,
        'mode': mode.name,
        'addressLine': addressLine,
        'phone1': phone1,
        'email': email,
        'controlCenter': controlCenter.name,
        'websiteEnabled': websiteEnabled,
        'websiteDomain': websiteDomain,
        'staffing': staffing.name,
        'bagThresholdKg': bagThresholdKg,
        'payBelowThreshold': payBelowThreshold,
        'payAtOrAboveThreshold': payAtOrAboveThreshold,
        'poeLaborPerBag': poeLaborPerBag,
        'currency': currency,
        'portalUrl': portalUrl,
        'cloudToken': cloudToken,
        'machineId': machineId,
        'branchId': branchId,
        'branchName': branchName,
        'setupComplete': setupComplete,
      };

  factory ProduceProfile.fromJson(Map<String, dynamic> j) => ProduceProfile(
        companyName: j['companyName'] ?? '',
        logoPath: j['logoPath'] ?? '',
        loginImagePath: j['loginImagePath'] ?? '',
        mode: OperationMode.values.firstWhere((m) => m.name == j['mode'],
            orElse: () => OperationMode.offlineOnly),
        addressLine: j['addressLine'] ?? '',
        phone1: j['phone1'] ?? '',
        email: j['email'] ?? '',
        controlCenter: ControlCenterChoice.values.firstWhere(
            (c) => c.name == j['controlCenter'],
            orElse: () => ControlCenterChoice.desktopApp),
        websiteEnabled: j['websiteEnabled'] ?? false,
        websiteDomain: j['websiteDomain'] ?? '',
        staffing: StaffingMode.values.firstWhere(
            (s) => s.name == j['staffing'],
            orElse: () => StaffingMode.ownerOnly),
        bagThresholdKg: (j['bagThresholdKg'] ?? 150).toDouble(),
        payBelowThreshold: (j['payBelowThreshold'] ?? 1000).toDouble(),
        payAtOrAboveThreshold:
            (j['payAtOrAboveThreshold'] ?? 1500).toDouble(),
        poeLaborPerBag: (j['poeLaborPerBag'] ?? 1500).toDouble(),
        currency: j['currency'] ?? 'UGX',
        portalUrl: j['portalUrl'] ?? '',
        cloudToken: j['cloudToken'] ?? '',
        machineId: j['machineId'] ?? '',
        // `??` on the emptiness check rather than on the value: a profile
        // written before this field existed has no key at all, and a
        // non-nullable String cannot take the null a plain `j[...] ?? 'main'`
        // would let through when the key is present and empty.
        branchId: switch ((j['branchId'] ?? '').toString().trim()) {
          '' => 'main',
          final b => b,
        },
        branchName: j['branchName'] ?? 'Main Yard',
        setupComplete: j['setupComplete'] ?? false,
      );
}

class ProduceConfig {
  ProduceConfig._();
  static final ProduceConfig instance = ProduceConfig._();

  ProduceProfile profile = ProduceProfile();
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
      final f = File(p.join(dir.path, 'produce_profile.json'));
      if (!await f.exists()) return false;
      profile = ProduceProfile.fromJson(jsonDecode(await f.readAsString()));
      _logoCache = null;
      return profile.setupComplete;
    } catch (_) {
      return false;
    }
  }

  Future<void> save() async {
    final dir = await _profileDir();
    await File(p.join(dir.path, 'produce_profile.json')).writeAsString(
        const JsonEncoder.withIndent('  ').convert(profile.toJson()));
  }

  Future<String> importLogo(String sourcePath) async {
    final dir = await _profileDir();
    final dest = p.join(dir.path, 'logo${p.extension(sourcePath)}');
    final destFile = File(dest);
    if (await destFile.exists()) await destFile.delete();
    await File(sourcePath).copy(dest);
    _logoCache = null;
    return dest;
  }

  /// The picture that fills the left half of the sign-in screen. Kept under a
  /// separate name so replacing one image never overwrites the other.
  Future<String> importLoginImage(String sourcePath) async {
    final dir = await _profileDir();
    final dest = p.join(dir.path, 'login_image${p.extension(sourcePath)}');
    final destFile = File(dest);
    if (await destFile.exists()) await destFile.delete();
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

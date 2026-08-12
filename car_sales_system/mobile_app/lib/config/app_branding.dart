import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show FileImage;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// What [AppBranding.applyFromSystem] actually changed, so the caller can
/// report it back to the system that pushed the update.
class BrandingUpdate {
  const BrandingUpdate({required this.nameApplied, required this.logoApplied});

  final bool nameApplied;
  final bool logoApplied;
}

/// Company branding for the control-center app. Name and logo are set on first
/// run (or synced from the desktop's company profile) instead of being
/// hardcoded to any one business — the app ships with no company artwork.
class AppBranding {
  static const String _namePrefsKey = 'company_name';
  static const String _taglinePrefsKey = 'company_tagline';
  static const String _logoPrefsKey = 'company_logo_path';

  static String _companyName = 'My Company';
  static String _tagline = '';
  static String _logoPath = '';
  static Uint8List? _logoCache;

  static String get companyName => _companyName;
  static String get tagline => _tagline;
  static String get logoPath => _logoPath;

  /// Bumped whenever the name or logo changes, so `CompanyLogo` and any other
  /// branded widget repaints without a full app restart.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _companyName = prefs.getString(_namePrefsKey) ?? 'My Company';
    _tagline = prefs.getString(_taglinePrefsKey) ?? '';
    _logoPath = prefs.getString(_logoPrefsKey) ?? '';
    _logoCache = null;
    await logoBytes();
    revision.value++;
  }

  static Future<void> setCompanyName(String name) async {
    _companyName = name;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_namePrefsKey, name);
    revision.value++;
  }

  /// Adopts the branding published by the desktop system this control app is
  /// paired with, so the control panel shows that dealership rather than a
  /// placeholder.
  ///
  /// Two callers, deliberately sharing one path:
  ///  * the pairing scan, from the QR payload — text only, no `logo` key;
  ///  * `POST /api/branding` from the paired desktop over the LAN, which does
  ///    carry `logo` as base64 (a logo image does not fit in a QR code).
  ///
  /// Absent keys are left untouched, so a text-only pairing never wipes a logo
  /// that arrived earlier.
  static Future<BrandingUpdate> applyFromSystem(
      Map<String, dynamic> company) async {
    final prefs = await SharedPreferences.getInstance();
    var nameApplied = false;
    var logoApplied = false;

    final name = (company['name'] ?? '').toString().trim();
    if (name.isNotEmpty) {
      _companyName = name;
      await prefs.setString(_namePrefsKey, name);
      nameApplied = true;
    }

    if (company.containsKey('tagline')) {
      final tagline = (company['tagline'] ?? '').toString().trim();
      _tagline = tagline;
      if (tagline.isEmpty) {
        await prefs.remove(_taglinePrefsKey);
      } else {
        await prefs.setString(_taglinePrefsKey, tagline);
      }
    }

    final rawLogo = company['logo'];
    if (rawLogo is String && rawLogo.trim().isNotEmpty) {
      try {
        await _writeLogoBytes(base64Decode(rawLogo.trim()));
        logoApplied = true;
      } catch (_) {
        // A malformed logo must not cost us the name/tagline we just applied.
      }
    } else if (rawLogo == null && company.containsKey('logo')) {
      // An explicit null means the system cleared its logo.
      await clearLogo();
    }

    revision.value++;
    return BrandingUpdate(nameApplied: nameApplied, logoApplied: logoApplied);
  }

  /// Persists raw logo bytes pushed by the paired system.
  ///
  /// The filename carries a timestamp and the previous file is deleted: reusing
  /// one path lets Flutter's image cache keep serving the old picture, which is
  /// exactly how "replace logo" broke on the desktop side.
  static Future<void> _writeLogoBytes(Uint8List bytes) async {
    if (bytes.isEmpty) return;
    final dir = await getApplicationDocumentsDirectory();
    final branding = Directory(p.join(dir.path, 'branding'));
    if (!await branding.exists()) await branding.create(recursive: true);

    final dest =
        p.join(branding.path, 'logo_${DateTime.now().millisecondsSinceEpoch}.png');
    await File(dest).writeAsBytes(bytes);

    await _deleteLogoFilesExcept(branding, keep: dest);
    _logoPath = dest;
    _logoCache = bytes;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_logoPrefsKey, dest);
  }

  static Future<void> _deleteLogoFilesExcept(Directory branding,
      {required String keep}) async {
    try {
      await for (final entity in branding.list(followLinks: false)) {
        if (entity is! File || entity.path == keep) continue;
        final base = p.basenameWithoutExtension(entity.path);
        if (base == 'logo' || base.startsWith('logo_')) {
          await entity.delete();
          await FileImage(entity).evict();
        }
      }
    } catch (_) {
      // A leftover file is harmless; never fail an update over cleanup.
    }
  }

  /// Copy the picked image into app storage and use it as the company logo.
  static Future<void> setLogo(String sourcePath) async {
    final dir = await getApplicationDocumentsDirectory();
    final branding = Directory(p.join(dir.path, 'branding'));
    if (!await branding.exists()) await branding.create(recursive: true);
    final dest = p.join(branding.path, 'logo${p.extension(sourcePath)}');
    await File(sourcePath).copy(dest);

    _logoPath = dest;
    _logoCache = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_logoPrefsKey, dest);
    await logoBytes();
    revision.value++;
  }

  static Future<void> clearLogo() async {
    _logoPath = '';
    _logoCache = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_logoPrefsKey);
    revision.value++;
  }

  /// Cached logo bytes for synchronous callers; empty until [logoBytes] runs.
  static Uint8List get logoBytesSync => _logoCache ?? Uint8List(0);

  /// The company logo bytes, or empty when none has been set. There is no
  /// bundled fallback image on purpose — callers render [initials] instead.
  static Future<Uint8List> logoBytes() async {
    if (_logoCache != null) return _logoCache!;
    if (_logoPath.isNotEmpty) {
      final f = File(_logoPath);
      if (await f.exists()) {
        _logoCache = await f.readAsBytes();
        return _logoCache!;
      }
    }
    return Uint8List(0);
  }

  /// Up to two initials from the company name, for the no-logo placeholder.
  static String get initials {
    final words = _companyName
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    if (words.isEmpty) return '';
    return words.take(2).map((w) => w[0].toUpperCase()).join();
  }
}

import 'package:shared_preferences/shared_preferences.dart';

/// The operator's Archive credentials and tag.
///
/// These stay on this machine. The player apps — Windows, Linux, the
/// television — never see them: they find films by searching for the public
/// tag, which needs no authentication at all. An S3 secret inside something
/// that installs on a customer's TV is a secret anyone can pull out and write
/// to your Archive account with.
class ControlConfig {
  ControlConfig._();
  static final instance = ControlConfig._();

  static const _kAccess = 'ia_access_key';
  static const _kSecret = 'ia_secret_key';
  static const _kTag = 'ia_subject_tag';

  String accessKey = '';
  String secretKey = '';

  /// The subject tag written onto every upload, and the thing Movie Box
  /// searches for. Defaults to something recognisable so an operator who never
  /// changes it still gets a working pair of halves.
  String subjectTag = 'theyemoviebox';

  bool get ready =>
      accessKey.isNotEmpty && secretKey.isNotEmpty && subjectTag.isNotEmpty;

  /// What to paste into Movie Box's own Settings, so the two halves agree.
  String get playerQuery => 'subject:("$subjectTag")';

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    accessKey = prefs.getString(_kAccess) ?? '';
    secretKey = prefs.getString(_kSecret) ?? '';
    subjectTag = prefs.getString(_kTag) ?? 'theyemoviebox';
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kAccess, accessKey.trim());
    await prefs.setString(_kSecret, secretKey.trim());
    await prefs.setString(_kTag, subjectTag.trim());
  }
}

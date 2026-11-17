import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../brokers/broker.dart';

/// Where the broker token lives.
///
/// Not the database, and the reason is worth stating once. `TheyeStorage`
/// puts every product's SQLite file in a *visible* folder on purpose --
/// `~/Theye`, `%PUBLIC%\Theye` -- so a shopkeeper can find and back up their
/// own records without being talked through a hidden path. That is right for
/// a stock list and wrong for a credential that can move money. On top of
/// that, `CloudSync` mirrors named tables to the company portal, so a token
/// in one of them would be readable by anyone with the machine *and* anyone
/// with the portal login.
///
/// This puts it in the operating system's own store instead: libsecret on
/// Linux, Keychain on macOS, DPAPI on Windows. The database keeps only the
/// account id and whether it is a practice account -- enough to show which
/// account is attached, useless to anyone who copies the file.
class BrokerVault {
  BrokerVault({FlutterSecureStorage? storage})
    : _store = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _store;

  static String _namespace = 'forex_terminal';

  /// Select once at startup, so the demo app never reads or overwrites the
  /// production app's saved broker token.
  static void configureNamespace(String namespace) => _namespace = namespace;

  static String get _appIdKey => '$_namespace.broker.app_id';
  static String get _tokenKey => '$_namespace.broker.token';
  static String get _labelKey => '$_namespace.broker.label';
  static String get _authKey => '$_namespace.broker.auth';
  static String get _demoKey => '$_namespace.broker.demo';
  static String get _accountKey => '$_namespace.broker.account';

  Future<void> save(BrokerCredentials credentials) async {
    await _store.write(key: _appIdKey, value: credentials.appId);
    await _store.write(key: _tokenKey, value: credentials.token);
    await _store.write(key: _labelKey, value: credentials.label ?? '');
    await _store.write(
      key: _authKey,
      value: credentials.usePat ? 'pat' : 'legacy',
    );
    await _store.write(
      key: _demoKey,
      value: credentials.demo ? 'demo' : 'real',
    );
    await _store.write(key: _accountKey, value: credentials.accountId ?? '');
  }

  /// Null when nothing has been saved, which is the state a fresh install is
  /// in and a perfectly good one: the terminal reads history and draws charts
  /// without any credential at all.
  Future<BrokerCredentials?> read() async {
    final appId = await _store.read(key: _appIdKey);
    final token = await _store.read(key: _tokenKey);
    if (appId == null || token == null || token.isEmpty) return null;
    final label = await _store.read(key: _labelKey);
    return BrokerCredentials(
      appId: appId,
      token: token,
      usePat: await _store.read(key: _authKey) == 'pat',
      demo: await _store.read(key: _demoKey) != 'real',
      accountId: await _store.read(key: _accountKey),
      label: (label == null || label.isEmpty) ? null : label,
    );
  }

  /// Forget the account. Used when signing the desk out of a broker, and it
  /// deletes rather than blanks -- a blanked key still reads as "something
  /// was here", and the next `read` would hand back an empty token.
  Future<void> forget() async {
    await _store.delete(key: _appIdKey);
    await _store.delete(key: _tokenKey);
    await _store.delete(key: _labelKey);
    await _store.delete(key: _authKey);
    await _store.delete(key: _demoKey);
    await _store.delete(key: _accountKey);
  }
}

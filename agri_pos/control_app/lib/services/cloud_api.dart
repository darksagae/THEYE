import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/app_branding.dart';

/// Client for the per-company cloud portal. In online/both mode the main POS
/// syncs its tables to the client's own Neon database; this app reads them
/// through the portal API using the client token.
class CloudApi {
  CloudApi._();
  static final CloudApi instance = CloudApi._();

  /// Which branch every read is scoped to, or null for all of them — the
  /// owner's view.
  ///
  /// Only pharma's control app had this, and it had it by opening the client's
  /// Postgres from the phone. It is a query parameter on the portal now, so
  /// these three get per-branch figures for the first time.
  static String? branchFilter;

  /// Appends the branch to a portal path, when one is selected.
  String _scoped(String path) => branchFilter == null
      ? path
      : '$path${path.contains('?') ? '&' : '?'}branch='
          '${Uri.encodeQueryComponent(branchFilter!)}';

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (AppBranding.clientToken.isNotEmpty)
          'Authorization': 'Bearer ${AppBranding.clientToken}',
      };

  Uri _u(String path) => Uri.parse('${AppBranding.serverUrl}$path');

  /// Sign in with the manager credentials created in the main app.
  Future<(bool, String)> login(String username, String password) async {
    try {
      final res = await http
          .post(_u('/api/control/login'),
              headers: _headers,
              body: jsonEncode({'username': username, 'password': password}))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final j = jsonDecode(res.body) as Map<String, dynamic>;
        await AppBranding.save(
            token: j['token'] as String?,
            name: j['companyName'] as String?);
        return (true, 'ok');
      }
      return (false, 'Login rejected (${res.statusCode})');
    } catch (e) {
      return (
        false,
        'Could not reach the cloud portal. Check the server URL and your '
            'internet connection.'
      );
    }
  }

  /// Generic list fetch; every tab reads its rows through this.
  Future<List<Map<String, dynamic>>> list(String path) async {
    final res = await http
        .get(_u(_scoped(path)), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('Server returned ${res.statusCode}');
    }
    final body = jsonDecode(res.body);
    final rows = body is List ? body : (body['rows'] ?? body['data'] ?? []);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> summary() async {
    final res = await http
        .get(_u(_scoped('/api/control/summary')), headers: _headers)
        .timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      throw Exception('Server returned ${res.statusCode}');
    }
    return jsonDecode(res.body) as Map<String, dynamic>;
  }
}

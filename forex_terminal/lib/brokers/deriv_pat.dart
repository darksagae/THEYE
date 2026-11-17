import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'broker.dart';

typedef DerivRestCall =
    Future<Map<String, dynamic>> Function(
      String method,
      Uri uri,
      Map<String, String> headers,
    );

class DerivPatSession {
  const DerivPatSession(this.account, this.url);
  final AccountSnapshot account;
  final Uri url;

  static Future<DerivPatSession> open(
    BrokerCredentials credentials, {
    DerivRestCall? request,
  }) async {
    if (credentials.appId.trim().isEmpty || credentials.token.trim().isEmpty) {
      throw const BrokerException(
        'Enter your registered PAT application ID and Personal Access Token.',
      );
    }
    final call = request ?? _request;
    final headers = {
      'Authorization': 'Bearer ${credentials.token}',
      'Deriv-App-ID': credentials.appId,
      'Accept': 'application/json',
    };
    final reply = await call(
      'GET',
      Uri.https('api.derivws.com', '/trading/v1/options/accounts'),
      headers,
    );
    final data = reply['data'];
    if (data is! List) {
      throw const BrokerException(
        'Deriv returned an invalid Options account list.',
      );
    }
    final matches = data
        .whereType<Map>()
        .where(
          (a) =>
              a['account_type'] == (credentials.demo ? 'demo' : 'real') &&
              a['status'] == 'active' &&
              (credentials.accountId == null ||
                  credentials.accountId!.isEmpty ||
                  a['account_id'] == credentials.accountId),
        )
        .toList();
    if (matches.isEmpty) {
      throw BrokerException(
        'No active ${credentials.demo ? 'demo' : 'real'} Options trading account matches. Check the account ID and create the trading account in Deriv if needed. A Wallet is not an Options trading account.',
      );
    }
    if (matches.length != 1) {
      throw const BrokerException(
        'Multiple Options accounts match. Enter the exact trading account ID to choose one.',
      );
    }
    final a = matches.single;
    final id = a['account_id'];
    final currency = a['currency'];
    final balance = double.tryParse('${a['balance']}');
    if (id is! String ||
        !RegExp(r'^[A-Za-z0-9]+$').hasMatch(id) ||
        currency is! String ||
        currency.isEmpty ||
        balance == null ||
        !balance.isFinite) {
      throw const BrokerException(
        'Deriv returned incomplete trading account details.',
      );
    }
    final otp = await call(
      'POST',
      Uri.https('api.derivws.com', '/trading/v1/options/accounts/$id/otp'),
      headers,
    );
    final payload = otp['data'];
    final url = payload is Map ? Uri.tryParse('${payload['url']}') : null;
    final mode = credentials.demo ? 'demo' : 'real';
    // Never leak a bearer token to a redirect or connect a demo selection to real funds.
    if (url == null ||
        url.scheme != 'wss' ||
        url.host != 'api.derivws.com' ||
        url.hasPort ||
        url.userInfo.isNotEmpty ||
        url.path != '/trading/v1/options/ws/$mode' ||
        (url.queryParameters['otp'] ?? '').isEmpty) {
      throw const BrokerException(
        'Deriv returned an invalid authenticated connection URL or a different account mode.',
      );
    }
    return DerivPatSession(
      AccountSnapshot(
        accountId: id,
        currency: currency,
        balance: balance,
        isDemo: credentials.demo,
      ),
      url,
    );
  }

  static Future<Map<String, dynamic>> _request(
    String method,
    Uri uri,
    Map<String, String> headers,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client
          .openUrl(method, uri)
          .timeout(const Duration(seconds: 15));
      request.followRedirects = false;
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 401) {
        throw const BrokerException(
          'Deriv rejected authentication (401). Check the PAT application ID, token expiry, and that the token belongs to this application.',
        );
      }
      if (response.statusCode == 403) {
        throw const BrokerException(
          'Deriv denied API access (403). Check the token Trade permission and application access.',
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw BrokerException(
          'Deriv REST request failed (HTTP ${response.statusCode}). No order was sent.',
        );
      }
      final data = jsonDecode(body);
      if (data is! Map<String, dynamic>) throw const FormatException();
      return data;
    } on BrokerException {
      rethrow;
    } on TimeoutException {
      throw const BrokerException(
        'Deriv REST connection timed out. Check network access to api.derivws.com.',
      );
    } on FormatException {
      throw const BrokerException('Deriv returned an unreadable API response.');
    } catch (_) {
      throw const BrokerException(
        'Could not reach the Deriv API securely. Check your internet connection and firewall.',
      );
    } finally {
      client.close(force: true);
    }
  }
}

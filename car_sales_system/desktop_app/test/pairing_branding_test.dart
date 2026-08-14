// The pairing QR must carry the company block, because that is how the control
// app learns which dealership it belongs to. It used to send only 'app' and the
// control panel showed a generic placeholder forever.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:car_sales_system/services/company/company_config.dart';
import 'package:car_sales_system/services/pairing_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory scratch;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    scratch = await Directory.systemTemp.createTemp('pairing_branding');
    CompanyConfig.instance
      ..useProfileDirectory(scratch)
      ..profile.companyName = 'Kampala Auto Traders'
      ..profile.tagline = 'Drive Happy'
      ..profile.phone1 = '+256700000000'
      ..profile.email = 'sales@kampalaauto.example';
  });

  tearDown(() async {
    if (await scratch.exists()) await scratch.delete(recursive: true);
  });

  test('pairing payload carries the company block', () async {
    final payload = await PairingService().buildPairingPayload();

    final company = payload['company'] as Map<String, dynamic>;
    expect(company['name'], 'Kampala Auto Traders');
    expect(company['tagline'], 'Drive Happy');
    expect(company['phone'], '+256700000000');
    expect(company['email'], 'sales@kampalaauto.example');
  });

  test('pairing payload still carries device_id and token', () async {
    final payload = await PairingService().buildPairingPayload();

    expect((payload['device_id'] as String), isNotEmpty);
    expect((payload['token'] as String), isNotEmpty);
    expect(payload['version'], 1);
  });

  test('payload stays small enough to encode as a QR', () async {
    final payload = await PairingService().buildPairingPayload();
    final encoded = jsonEncode(payload);

    // qr_flutter tops out around 2.9 KB of binary data; staying well under it
    // is what keeps the logo out of the QR and on the /api/branding push.
    expect(encoded.length, lessThan(1000),
        reason: 'pairing QR payload must not grow into unscannable territory');
  });

  test('a company that has not run the wizard still pairs', () async {
    CompanyConfig.instance.profile = CompanyProfile();

    final payload = await PairingService().buildPairingPayload();
    final company = payload['company'] as Map<String, dynamic>;

    expect((payload['token'] as String), isNotEmpty);
    expect(company['name'], isNotEmpty, reason: 'falls back to a placeholder');
  });
}

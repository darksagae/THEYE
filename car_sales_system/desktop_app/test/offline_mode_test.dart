// "Offline only" has to mean something at runtime.
//
// Before this, the mode was collected in the wizard and then checked in exactly
// one place (main.dart), so an offline install still tried to sync, pair and
// phone home. These tests pin the gate that every cloud entry point consults.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:car_sales_system/services/company/company_config.dart';

void main() {
  late Directory scratch;
  late CompanyConfig config;

  setUp(() async {
    scratch = await Directory.systemTemp.createTemp('offline_mode');
    config = CompanyConfig.instance..useProfileDirectory(scratch);
  });

  tearDown(() async {
    if (await scratch.exists()) await scratch.delete(recursive: true);
  });

  group('cloudEnabled', () {
    test('is false for an offline-only company', () {
      config.profile
        ..setupComplete = true
        ..mode = OperationMode.offlineOnly;

      expect(config.cloudEnabled, isFalse);
      expect(config.controlCentreEnabled, isFalse);
    });

    test('is true for online-only', () {
      config.profile
        ..setupComplete = true
        ..mode = OperationMode.onlineOnly;

      expect(config.cloudEnabled, isTrue);
      expect(config.controlCentreEnabled, isTrue);
    });

    test('is true for offline + online', () {
      config.profile
        ..setupComplete = true
        ..mode = OperationMode.both;

      expect(config.cloudEnabled, isTrue);
      expect(config.controlCentreEnabled, isTrue);
    });

    test('is false before setup completes, whatever the mode', () {
      // Nothing should phone home from a system still in the wizard.
      for (final mode in OperationMode.values) {
        config.profile
          ..setupComplete = false
          ..mode = mode;
        expect(config.cloudEnabled, isFalse, reason: 'mode $mode pre-setup');
      }
    });
  });

  group('profile mode helpers', () {
    test('offline-only still uses the local database', () {
      config.profile.mode = OperationMode.offlineOnly;
      expect(config.profile.usesLocalDb, isTrue);
      expect(config.profile.usesCloud, isFalse);
    });

    test('online-only does not use the local database', () {
      config.profile.mode = OperationMode.onlineOnly;
      expect(config.profile.usesLocalDb, isFalse);
      expect(config.profile.usesCloud, isTrue);
    });

    test('both uses local and cloud', () {
      config.profile.mode = OperationMode.both;
      expect(config.profile.usesLocalDb, isTrue);
      expect(config.profile.usesCloud, isTrue);
    });
  });

  test('mode survives a save/load round trip', () async {
    config.profile
      ..companyName = 'Kampala Auto Traders'
      ..mode = OperationMode.offlineOnly
      ..setupComplete = true;
    await config.save();

    // Reload from disk into a fresh profile.
    config.profile = CompanyProfile();
    expect(config.cloudEnabled, isFalse);

    await config.load();
    expect(config.profile.mode, OperationMode.offlineOnly);
    expect(config.cloudEnabled, isFalse);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharma_pos/config/pos_config.dart';
import 'package:pharma_pos/config/theye_storage.dart';
import 'package:pharma_pos/models/models.dart';

void main() {
  group('branch identity', () {
    test('normalizeBranchCode lowercases and slugifies', () {
      expect(PosConfig.normalizeBranchCode(' Kampala Main '), 'kampala-main');
      expect(PosConfig.normalizeBranchCode('Entebbe!!'), 'entebbe');
    });

    test('validateBranchCode rejects empty and illegal shapes', () {
      expect(PosConfig.validateBranchCode(''), isNotNull);
      expect(PosConfig.validateBranchCode('-bad'), isNotNull);
      expect(PosConfig.validateBranchCode('ok_shop-1'), isNull);
    });

    test('validateBranchName requires a non-empty label', () {
      expect(PosConfig.validateBranchName('  '), isNotNull);
      expect(PosConfig.validateBranchName('Main Branch'), isNull);
    });

    test('legacy JSON without branchCode reuses branchId as code', () {
      final p = PosProfile.fromJson({
        'branchId': 'kampala',
        'branchName': 'Kampala Shop',
        'setupComplete': true,
      });
      expect(p.branchId, 'kampala');
      expect(p.branchCode, 'kampala');
      expect(p.branchName, 'Kampala Shop');
      expect(p.toJson()['branchCode'], 'kampala');
    });

    test('explicit null branch fields never throw and stay non-null Strings', () {
      final p = PosProfile.fromJson({
        'branchId': null,
        'branchCode': null,
        'branchName': null,
        'setupComplete': true,
      });
      expect(p.branchId, isA<String>());
      expect(p.branchCode, isA<String>());
      expect(p.branchName, isA<String>());
      expect(p.branchId, 'main');
      expect(p.branchCode, 'main');
      expect(p.branchName, 'Main Branch');
      // Simulated hot-reload / unsound write of null into backing store.
      p.branchId = null;
      p.branchCode = null;
      p.branchName = null;
      expect(p.branchId, 'main');
      expect(p.branchCode, 'main');
      expect(p.branchName, 'Main Branch');
      PosConfig.ensureBranchIdentity(p);
      expect(p.branchCode, 'main');
      expect(p.toJson()['branchCode'], isA<String>());
    });

    test('new JSON keeps separate branchId and branchCode', () {
      final p = PosProfile.fromJson({
        'branchId': 'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
        'branchCode': 'entebbe',
        'branchName': 'Entebbe Depot',
      });
      expect(p.branchId, 'a1b2c3d4-e5f6-7890-abcd-ef1234567890');
      expect(p.branchCode, 'entebbe');
    });

    test('ensureBranchIdentity mints UUID on first-run finish', () {
      final p = PosProfile(branchId: 'main', branchCode: 'kampala');
      PosConfig.ensureBranchIdentity(p, mintIdIfLegacyDefault: true);
      expect(p.branchCode, 'kampala');
      expect(p.branchId, isNot('main'));
      expect(p.branchId.contains('-'), isTrue);
    });

    test('ensureBranchIdentity does not rewrite existing non-main id', () {
      final p = PosProfile(
        branchId: 'legacy-kampala',
        branchCode: 'kampala',
        branchName: 'Kampala',
      );
      PosConfig.ensureBranchIdentity(p, mintIdIfLegacyDefault: true);
      expect(p.branchId, 'legacy-kampala');
    });
  });

  group('setup overrides', () {
    test('applySetupOverrides writes validated wizard fields', () {
      final p = PosProfile();
      final err = PosConfig.applySetupOverrides(
        p,
        companyName: 'City Pharmacy Ltd',
        tagline: 'Care that works',
        addressLine: 'Kampala',
        phone1: '+256700000000',
        phone2: '',
        email: 'shop@example.com',
        receiptFooter: 'Thank you',
        currency: 'ugx',
        taxEnabled: true,
        vatRateText: '18',
        tin: '1000123456',
        trn: '',
        barcodeLabelPrinter: true,
        barcodeScanner: false,
        cashDrawerEnabled: true,
        purchaseOrdersEnabled: false,
        lowStockText: '7',
        branchCode: 'Kampala Main',
        branchName: 'Kampala Main Shop',
        mode: OperationMode.both,
        sellingMode: SellingMode.retail,
        controlCenter: ControlCenterChoice.phoneApp,
        websiteEnabled: false,
        websiteDomain: '',
      );
      expect(err, isNull);
      expect(p.companyName, 'City Pharmacy Ltd');
      expect(p.currency, 'UGX');
      expect(p.taxEnabled, isTrue);
      expect(p.vatRate, 18);
      expect(p.defaultLowStockThreshold, 7);
      expect(p.branchCode, 'kampala-main');
      expect(p.branchName, 'Kampala Main Shop');
      expect(p.barcodeLabelPrinter, isTrue);
      expect(p.cashDrawerEnabled, isTrue);
      expect(p.purchaseOrdersEnabled, isFalse);
      expect(p.mode, OperationMode.both);
    });

    test('legacy JSON defaults feature flags on', () {
      final p = PosProfile.fromJson({'setupComplete': true});
      expect(p.cashDrawerEnabled, isTrue);
      expect(p.purchaseOrdersEnabled, isTrue);
      final json = p.toJson();
      expect(json['cashDrawerEnabled'], isTrue);
      expect(json['purchaseOrdersEnabled'], isTrue);
    });

    test('applySetupOverrides rejects VAT without TIN', () {
      final p = PosProfile();
      final err = PosConfig.applySetupOverrides(
        p,
        companyName: 'City Pharmacy Ltd',
        tagline: '',
        addressLine: '',
        phone1: '+256700000000',
        phone2: '',
        email: '',
        receiptFooter: 'Thanks',
        currency: 'UGX',
        taxEnabled: true,
        vatRateText: '18',
        tin: '',
        trn: '',
        barcodeLabelPrinter: false,
        barcodeScanner: false,
        cashDrawerEnabled: true,
        purchaseOrdersEnabled: true,
        lowStockText: '5',
        branchCode: 'main',
        branchName: 'Main Branch',
        mode: OperationMode.offlineOnly,
        sellingMode: SellingMode.retail,
        controlCenter: ControlCenterChoice.desktopApp,
        websiteEnabled: false,
        websiteDomain: '',
      );
      expect(err, contains('TIN'));
    });
  });

  group('profile persistence', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('pharma_pos_config_');
      TheyeStorage.overrideRootForTesting(tmp);
      PosConfig.instance.resetForTesting();
    });

    tearDown(() async {
      PosConfig.instance.resetForTesting();
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    test('save/load round-trips branch identity', () async {
      final cfg = PosConfig.instance;
      cfg.profile
        ..companyName = 'Test Pharma Shop'
        ..branchCode = 'jinja'
        ..branchName = 'Jinja Branch'
        ..setupComplete = true;
      PosConfig.ensureBranchIdentity(
        cfg.profile,
        mintIdIfLegacyDefault: true,
      );
      final id = cfg.profile.branchId;
      await cfg.save();

      cfg.resetForTesting();
      TheyeStorage.overrideRootForTesting(tmp);
      final ok = await cfg.load();
      expect(ok, isTrue);
      expect(cfg.profile.branchCode, 'jinja');
      expect(cfg.profile.branchName, 'Jinja Branch');
      expect(cfg.profile.branchId, id);

      final raw = jsonDecode(
        await File('${tmp.path}/company/pos_profile.json').readAsString(),
      ) as Map<String, dynamic>;
      expect(raw['branchId'], id);
      expect(raw['branchCode'], 'jinja');
    });
  });
}

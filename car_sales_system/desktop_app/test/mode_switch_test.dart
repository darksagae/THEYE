// The setup wizard's own closing screen says every choice it collects,
// mode included, "can be changed later under Settings → Company profile".
// That was false for mode: nothing in the running app ever read or wrote
// `CompanyProfile.mode` again after the wizard closed, so a company that
// picked Offline only at setup had no way back to Offline + Online short of
// reinstalling. This is what makes the promise true, and the direct answer
// to "if you choose offline you cannot proceed to hybrid" -- "hybrid" is
// what the app calls "Offline + Online".

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:car_sales_system/screens/company_profile_screen.dart';
import 'package:car_sales_system/services/company/company_config.dart';
import 'package:car_sales_system/services/company/developer_contact.dart';

void main() {
  late Directory scratch;
  late CompanyConfig config;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    scratch = await Directory.systemTemp.createTemp('mode_switch');
    config = CompanyConfig.instance..useProfileDirectory(scratch);
    config.profile
      ..companyName = 'Kampala Auto Traders'
      ..setupComplete = true
      ..mode = OperationMode.offlineOnly;
    // Widget tests run with no network, so a test that could reach the
    // no-cloud-yet branch would hang on the real request. Fail loudly
    // instead of hanging if a test reaches it without expecting to.
    DeveloperContact.debugNotifyOverride = ({required type, required message}) async {
      fail('unexpected 7VoidLabs request: type=$type');
    };
  });

  tearDown(() async {
    DeveloperContact.debugNotifyOverride = null;
    if (await scratch.exists()) await scratch.delete(recursive: true);
  });

  // `_setMode` awaits `CompanyConfig.save()`, real disk I/O -- widget tests
  // run on a fake clock that `pump()` alone never yields to, so that await
  // would simply never resolve without `runAsync` wrapping the tap. See
  // https://api.flutter.dev/flutter/flutter_test/WidgetTester/runAsync.html.
  Future<void> tapAndLetItSave(WidgetTester tester, String label) async {
    await tester.runAsync(() async {
      await tester.tap(find.text(label));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump();
  }

  testWidgets('an already-provisioned company can move to Offline + Online '
      'without leaving the screen', (tester) async {
    // Already has cloud credentials -- the state a company that once ran
    // online and stepped back to offline would be in. Switching back must
    // not re-request provisioning it already has.
    config.profile.cloudApiUrl = 'https://example.supabase.co';

    await tester.pumpWidget(const MaterialApp(home: CompanyProfileScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Offline only'), findsOneWidget);
    await tapAndLetItSave(tester, 'Offline + Online');

    expect(config.profile.mode, OperationMode.both);
    expect(find.textContaining('Already provisioned'), findsOneWidget);
  });

  testWidgets('switching back to Offline only never needs 7VoidLabs',
      (tester) async {
    config.profile
      ..mode = OperationMode.both
      ..cloudApiUrl = 'https://example.supabase.co';

    await tester.pumpWidget(const MaterialApp(home: CompanyProfileScreen()));
    await tester.pumpAndSettle();

    await tapAndLetItSave(tester, 'Offline only');

    expect(config.profile.mode, OperationMode.offlineOnly);
    expect(find.textContaining('7VoidLabs'), findsNothing,
        reason: 'turning cloud off is never a provisioning request');
  });

  testWidgets('picking the mode already selected does nothing', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CompanyProfileScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Offline only'));
    await tester.pumpAndSettle();

    // No save, no toast -- _setMode returns immediately when nothing changed,
    // so there is no real I/O in flight for this one and a plain pump suffices.
    expect(find.byType(SnackBar), findsNothing);
  });
}

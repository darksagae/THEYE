import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:car_sales_system/services/auth_service.dart';
import 'package:car_sales_system/utils/access_gate.dart';

/// The PIN guarding Payments, Demand Letters, Reminders and Reports.
///
/// This used to be two disconnected things at once: a genuinely hardcoded
/// `const String _kAccessCode = '5216'` in `home_screen.dart` that actually
/// gated the four tabs, and this file's own persisted, changeable code that
/// nothing ever called. The company profile screen is the one place left to
/// change it, and only for an admin -- both of which are new behaviour, so
/// both get a test.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the stored code', () {
    test('is 235711 until somebody changes it', () async {
      expect(AccessGate.defaultCode, '235711');
      expect(await AccessGate.currentCode(), '235711');
    });

    test('setCode is what currentCode reads back', () async {
      await AccessGate.setCode('9911');
      expect(await AccessGate.currentCode(), '9911');
    });

    test('a blank stored value falls back to the default rather than '
        'locking everyone out', () async {
      await AccessGate.setCode('   ');
      expect(await AccessGate.currentCode(), AccessGate.defaultCode);
    });
  });

  group('changing it', () {
    // A Scaffold ancestor, matching the real call site (Company Profile) --
    // the snackbar on a refused change needs one to attach to.
    Widget harness() => MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => AccessGate.showChangeDialog(context),
                child: const Text('Open'),
              ),
            ),
          ),
        );

    testWidgets('a staff account cannot even open the dialog', (tester) async {
      await AuthService().upsertLocalPassword(
          username: 'clerk', password: 'x', role: 'user');
      await AuthService().setCurrentUser('clerk');

      await tester.pumpWidget(harness());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Access code'), findsNothing,
          reason: 'the change dialog opened for a non-admin');
      expect(find.text('Only an admin can change the access code'),
          findsOneWidget);
    });

    testWidgets('an admin account can', (tester) async {
      await AuthService().upsertLocalPassword(
          username: 'owner', password: 'x', role: 'admin');
      await AuthService().setCurrentUser('owner');

      await tester.pumpWidget(harness());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Access code'), findsOneWidget);
    });

    testWidgets('nobody signed in is treated the same as staff', (tester) async {
      // No upsertLocalPassword, no setCurrentUser -- the state a freshly
      // installed machine is in before anyone has signed in at all.
      await tester.pumpWidget(harness());
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Access code'), findsNothing);
    });
  });
}

// Branding smoke tests.
//
// These cover the rule that keeps one client's artwork out of another's
// install: no logo uploaded means initials, never a bundled image.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:car_sales_system/services/company/company_config.dart';
import 'package:car_sales_system/widgets/company_logo.dart';

Widget _wrap(Widget child) =>
    MaterialApp(home: Scaffold(body: Center(child: child)));

void main() {
  setUp(() {
    CompanyConfig.instance.profile = CompanyProfile();
  });

  group('CompanyConfig.initials', () {
    test('takes the first letter of up to two words', () {
      CompanyConfig.instance.profile.companyName = 'Kampala Auto Traders';
      expect(CompanyConfig.instance.initials, 'KA');
    });

    test('handles a single word', () {
      CompanyConfig.instance.profile.companyName = 'Autoworks';
      expect(CompanyConfig.instance.initials, 'A');
    });

    test('is empty before the wizard runs', () {
      expect(CompanyConfig.instance.initials, '');
    });
  });

  group('CompanyLogo', () {
    testWidgets('falls back to initials when no logo is uploaded',
        (tester) async {
      CompanyConfig.instance.profile.companyName = 'Kampala Auto Traders';

      await tester.pumpWidget(_wrap(const CompanyLogo(width: 64, height: 64)));
      await tester.pumpAndSettle();

      expect(find.text('KA'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('uses the supplied placeholder over the initials mark',
        (tester) async {
      CompanyConfig.instance.profile.companyName = 'Kampala Auto Traders';

      await tester.pumpWidget(_wrap(
        const CompanyLogo(height: 24, placeholder: Text('Car Sales System')),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Car Sales System'), findsOneWidget);
      expect(find.text('KA'), findsNothing);
    });

    testWidgets('shows a car glyph when the company name is still blank',
        (tester) async {
      await tester.pumpWidget(_wrap(const CompanyLogo(width: 42, height: 42)));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.directions_car_rounded), findsOneWidget);
    });
  });
}

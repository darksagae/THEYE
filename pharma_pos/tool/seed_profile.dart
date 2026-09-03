// Fills in a completed company profile so the till starts at the login screen
// rather than the first-run wizard. A developer utility for driving the app.
//
//   flutter test tool/seed_profile.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:pharma_pos/config/pos_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('seed a completed profile', () async {
    final p = PosConfig.instance.profile;
    p.companyName = 'Nakawa Family Pharmacy';
    p.tagline = 'Open seven days';
    p.addressLine = 'Shop 4, Nakawa Market, Kampala';
    p.phone1 = '+256 772 445 189';
    p.email = 'counter@nakawapharmacy.ug';
    p.taxEnabled = true;
    p.tin = '1002345678';
    p.vatRate = 18;
    p.currency = 'UGX';
    p.receiptFooter = 'Goods once sold are not returnable without a receipt.';
    p.setupComplete = true;
    await PosConfig.instance.save();
    // ignore: avoid_print
    print('seeded ${p.companyName}, receiptFormat=${p.receiptFormat}');
  });
}

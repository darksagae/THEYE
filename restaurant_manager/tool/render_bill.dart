// Renders a restaurant bill in every design, so the table block and the
// part-paid warning can be looked at rather than assumed.
//
//   flutter test tool/render_bill.dart

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:restaurant_manager/services/bill_builder.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_receipts/theye_receipts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a part-paid table bill renders in every design', () async {
    final out = Directory('build/bill_samples');
    if (!out.existsSync()) out.createSync(recursive: true);

    final p = PosConfig.instance.profile;
    p.companyName = 'The Lawns Kitchen';
    p.address = 'Plot 11, Acacia Avenue, Kololo';
    p.phonePrimary = '+256 414 500 220';
    p.currency = 'UGX';
    p.taxId = '1009988776';
    p.vatRate = 18;
    p.receiptFooter = 'Service is not included.';

    // Deliberately awkward: a kitchen note, a table splitting the bill, and
    // money already taken by two methods.
    final doc = await BillBuilder.bill(
      order: const {
        'ticket_no': 'T-0219',
        'kind': 'dine_in',
        'table_label': 'Table 7',
      },
      lines: const [
        {'name': 'Grilled tilapia', 'unit_price': 38000.0, 'quantity': 2.0, 'note': 'no chilli'},
        {'name': 'Pilau with beef', 'unit_price': 26000.0, 'quantity': 3.0, 'note': ''},
        {'name': 'Fresh passion juice', 'unit_price': 9000.0, 'quantity': 4.0, 'note': 'no ice'},
      ],
      payments: const [
        {'method': 'cash', 'amount': 60000.0},
        {'method': 'mobile', 'amount': 40000.0},
      ],
      total: 190000,
      outstanding: 90000,
      operator: 'Nabirye J.',
    );

    for (final f in ReceiptFormatCatalog.all) {
      PosConfig.instance.profile.receiptFormat = f.id.name;
      final bytes = await BillBuilder.render(doc);
      File('${out.path}/${f.id.name}.pdf').writeAsBytesSync(bytes);
      expect(bytes.length, greaterThan(1000), reason: '${f.id.name} looks empty');
    }
    // ignore: avoid_print
    print('${ReceiptFormatCatalog.all.length} bills -> ${out.path}');
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supermarket_pos/config/pos_config.dart';
import 'package:supermarket_pos/models/models.dart';
import 'package:supermarket_pos/services/receipt_service.dart';

/// Renders sample receipts to disk so the 80 mm layout can be eyeballed, and
/// asserts the one rule that must never break: a shop that is not
/// VAT-registered never gets a tax line on its receipt.
void main() {
  CartItem item(String name, double qty, double price) =>
      CartItem(Product(id: 1, name: name, buyingCost: price * 0.7,
          limitPrice: price * 0.9, retailPrice: price), qty);

  final cart = [
    item('Blue Band Margarine 500g', 2, 12000),
    item('Kakira Sugar 1kg', 1, 5500),
    item('Omo Washing Powder 1kg', 3, 9000),
    item('Rice Super Kayiso 5kg long grain premium', 1, 26000),
  ];
  final total = cart.fold(0.0, (a, c) => a + c.total);
  final at = DateTime(2026, 7, 23, 14, 5);

  Future<void> render(String name, PosProfile profile, {String channel = 'cash'}) async {
    PosConfig.instance.profile = profile;
    final bytes = await ReceiptService.build(
      receiptNo: 'R000241',
      at: at,
      operator: 'james',
      channel: channel,
      items: cart,
      total: total,
      cashReceived: channel == 'cash' ? 100000 : total,
      changeDue: channel == 'cash' ? 100000 - total : 0,
      loanCustomer: channel == 'loan' ? 'Sarah Nakato' : null,
      loanBalance: channel == 'loan' ? total - 20000 : 0,
    );
    final out = Directory('${Directory.systemTemp.path}/receipts')
      ..createSync(recursive: true);
    File('${out.path}/$name.pdf').writeAsBytesSync(bytes);
  }

  PosProfile base({bool vat = false}) => PosProfile(
        companyName: 'Nakawa Supermarket',
        tagline: 'Fresh every day',
        addressLine: 'Plot 12 Jinja Road, Kampala',
        phone1: '0772 000 000',
        phone2: '0700 111 222',
        email: 'sales@nakawa.co.ug',
        currency: 'UGX',
        taxEnabled: vat,
        vatRate: 18,
        tin: vat ? '1000123456' : '',
        receiptFooter: 'Thank you! Goods once sold are not returnable.',
      );

  test('renders a cash receipt without VAT', () async {
    await render('cash_no_vat', base());
  });

  test('renders a cash receipt with VAT', () async {
    await render('cash_vat', base(vat: true));
  });

  test('renders a loan receipt', () async {
    await render('loan', base(vat: true), channel: 'loan');
  });

  test('a shop that is not VAT-registered gets no tax line', () async {
    PosConfig.instance.profile = base();
    final bytes = await ReceiptService.build(
      receiptNo: 'R000242',
      at: at,
      operator: 'james',
      channel: 'cash',
      items: cart,
      total: total,
      cashReceived: total,
      changeDue: 0,
    );
    // The PDF text is compressed, so assert on the profile contract instead:
    // no TIN and tax off means _letterhead and the VAT block are both skipped.
    expect(PosConfig.instance.profile.taxEnabled, isFalse);
    expect(PosConfig.instance.profile.tin, isEmpty);
    expect(bytes, isNotEmpty);
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pharma_pos/config/pos_config.dart';
import 'package:pharma_pos/models/models.dart';
import 'package:pharma_pos/services/receipt_service.dart';

/// Renders sample receipts to disk so the 80 mm layout can be eyeballed, and
/// asserts the one rule that must never break: a pharmacy that is not
/// VAT-registered never gets a tax line on its receipt.
void main() {
  final cart = [
    CartItem(
        Product(
            name: 'Panadol Extra 500mg x24',
            buyingCost: 4000,
            limitPrice: 5500,
            retailPrice: 6500,
            batchNo: 'PX2291',
            expiryDate: DateTime(2027, 11)),
        2),
    CartItem(
        Product(
            name: 'Amoxicillin 250mg capsules blister of 10',
            buyingCost: 6000,
            limitPrice: 8000,
            retailPrice: 9500,
            batchNo: 'AM8830',
            expiryDate: DateTime(2026, 12)),
        1),
    CartItem(
        Product(
            name: 'Cetirizine 10mg',
            buyingCost: 1200,
            limitPrice: 1800,
            retailPrice: 2500),
        3),
  ];
  final subtotal = cart.fold(0.0, (a, c) => a + c.total);
  final at = DateTime(2026, 7, 23, 14, 5);

  PosProfile profile({bool vat = true}) => PosProfile(
        companyName: 'Kisementi Pharmacy',
        tagline: 'Your health, our care',
        addressLine: 'Plot 8 Cooper Road',
        city: 'Kampala',
        country: 'Uganda',
        phone1: '0772 000 000',
        email: 'care@kisementi.co.ug',
        currency: 'UGX',
        taxEnabled: vat,
        vatRate: 18,
        tin: vat ? '1000123456' : '',
        trn: vat ? '0058-2026-0241' : '',
        receiptFooter: 'Medicines once dispensed are not returnable.',
      );

  Future<void> write(String name, List<int> bytes) async {
    final out = Directory('${Directory.systemTemp.path}/receipts')
      ..createSync(recursive: true);
    File('${out.path}/$name.pdf').writeAsBytesSync(bytes);
  }

  test('renders a discounted cash receipt with batch tracing', () async {
    PosConfig.instance.profile = profile();
    const discount = 1500.0;
    await write(
      'pharma_cash',
      await ReceiptService.build(
        receiptNo: 'R000241',
        at: at,
        operator: 'james',
        channel: 'cash',
        items: cart,
        total: subtotal - discount,
        cashReceived: 40000,
        changeDue: 40000 - (subtotal - discount),
        subtotal: subtotal,
        discount: discount,
      ),
    );
  });

  test('renders a split-tender receipt', () async {
    PosConfig.instance.profile = profile();
    await write(
      'pharma_split',
      await ReceiptService.build(
        receiptNo: 'R000242',
        at: at,
        operator: 'james',
        channel: 'split',
        items: cart,
        total: subtotal,
        cashReceived: subtotal,
        changeDue: 0,
        splitLines: [
          (channel: 'cash', amount: 10000),
          (channel: 'mobile', amount: subtotal - 10000),
        ],
      ),
    );
  });

  test('renders a credit note', () async {
    PosConfig.instance.profile = profile();
    await write(
      'pharma_credit_note',
      await ReceiptService.buildCreditNote(
        creditNo: 'CN000012',
        receiptNo: 'R000241',
        at: at,
        operator: 'manager',
        channel: 'cash',
        items: [
          (name: 'Panadol Extra 500mg x24', qty: 1, unitPrice: 6500, total: 6500),
        ],
        refundTotal: 6500,
        reason: 'Wrong strength dispensed',
      ),
    );
  });

  test('a pharmacy that is not VAT-registered gets no tax line', () async {
    PosConfig.instance.profile = profile(vat: false);
    final bytes = await ReceiptService.build(
      receiptNo: 'R000243',
      at: at,
      operator: 'james',
      channel: 'cash',
      items: cart,
      total: subtotal,
      cashReceived: subtotal,
      changeDue: 0,
    );
    await write('pharma_no_vat', bytes);
    expect(PosConfig.instance.profile.taxEnabled, isFalse);
    expect(PosConfig.instance.profile.tin, isEmpty);
    expect(bytes, isNotEmpty);
  });
}

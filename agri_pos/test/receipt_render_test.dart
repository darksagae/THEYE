import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:agri_pos/config/pos_config.dart';
import 'package:agri_pos/models/models.dart';
import 'package:agri_pos/services/receipt_service.dart';

/// Renders sample agri receipts (cash, card, split, credit note) so the 80 mm
/// layout can be eyeballed and split tenders are covered.
void main() {
  final cart = [
    CartItem(
      Product(
        name: 'NPK 17-17-17 50kg',
        buyingCost: 80000,
        limitPrice: 95000,
        retailPrice: 110000,
      ),
      1,
    ),
    CartItem(
      Product(
        name: 'Maize seed hybrid 2kg',
        buyingCost: 12000,
        limitPrice: 15000,
        retailPrice: 18000,
      ),
      2,
    ),
  ];
  final total = cart.fold(0.0, (a, c) => a + c.total);
  final at = DateTime(2026, 8, 9, 10, 15);

  PosProfile profile() => PosProfile(
        companyName: 'Green Harvest Agro',
        tagline: 'Inputs that work',
        addressLine: 'Jinja Road',
        city: 'Kampala',
        country: 'Uganda',
        phone1: '0700 000 000',
        email: 'shop@greenharvest.ug',
        currency: 'UGX',
        taxEnabled: true,
        vatRate: 18,
        tin: '1000123456',
        receiptFooter: 'Seeds once opened are not returnable.',
      );

  Future<void> write(String name, List<int> bytes) async {
    final out = Directory('${Directory.systemTemp.path}/agri_receipts')
      ..createSync(recursive: true);
    File('${out.path}/$name.pdf').writeAsBytesSync(bytes);
  }

  test('renders a card receipt', () async {
    PosConfig.instance.profile = profile();
    final bytes = await ReceiptService.build(
      receiptNo: 'A000101',
      at: at,
      operator: 'amina',
      channel: 'card',
      payMethod: 'Contactless',
      items: cart,
      total: total,
      cashReceived: total,
      changeDue: 0,
    );
    expect(bytes, isNotEmpty);
    await write('agri_card', bytes);
  });

  test('renders a split-tender receipt', () async {
    PosConfig.instance.profile = profile();
    final bytes = await ReceiptService.build(
      receiptNo: 'A000102',
      at: at,
      operator: 'amina',
      channel: 'split',
      items: cart,
      total: total,
      cashReceived: total,
      changeDue: 0,
      splitLines: [
        (channel: 'cash', amount: 50000),
        (channel: 'card', amount: total - 50000),
      ],
    );
    expect(bytes, isNotEmpty);
    await write('agri_split', bytes);
  });

  test('renders a credit note', () async {
    PosConfig.instance.profile = profile();
    final bytes = await ReceiptService.buildCreditNote(
      creditNo: 'CN000045',
      receiptNo: 'A000101',
      at: at,
      operator: 'manager',
      channel: 'cash',
      items: [
        (name: 'Maize seed hybrid 2kg', qty: 1, unitPrice: 18000, total: 18000),
      ],
      refundTotal: 18000,
      reason: 'Wrong variety sold',
    );
    expect(bytes, isNotEmpty);
    await write('agri_credit_note', bytes);
  });
}

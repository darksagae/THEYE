import 'package:intl/intl.dart';
import 'package:theye_receipts/theye_receipts.dart';

import '../config/pos_config.dart';
import '../models/models.dart';

/// Turns this till's sale into the shape the twenty shared designs read.
///
/// What is specific to this shop lives here; the designs know none of it and
/// render whatever sections they are handed, so a block added here appears on
/// all twenty at once.
class ReceiptDocBuilder {
  ReceiptDocBuilder._();

  static Future<ReceiptCompany> company() async {
    final p = PosConfig.instance.profile;
    final logo = await PosConfig.instance.logoBytes();
    return ReceiptCompany(
      name: p.companyName,
      tagline: p.tagline,
      addressLine: p.addressLine,
      phone: [p.phone1, p.phone2].where((e) => e.trim().isNotEmpty).join(' / '),
      email: p.email,
      currency: p.currency,
      tin: p.tin,
      trn: p.trn,
      taxEnabled: p.taxEnabled,
      vatRate: p.vatRate,
      logo: logo.isEmpty ? null : logo,
      footerNote: p.receiptFooter,
    );
  }

  static Future<ReceiptDoc> sale({
    required String receiptNo,
    required DateTime at,
    required String operator,
    required String channel,
    required List<CartItem> items,
    required double total,
    required double cashReceived,
    required double changeDue,
    String? loanCustomer,
    double loanBalance = 0,
    bool reprint = false,
  }) async {
    return ReceiptDoc(
      company: await company(),
      title: 'SALES RECEIPT',
      number: receiptNo,
      at: at,
      operator: operator,
      station: channel,
      customer: loanCustomer ?? '',
      lines: [
        for (final it in items)
          ReceiptLine(
            name: it.product.name,
            qty: it.qty,
            unitPrice: it.product.retailPrice,
            total: it.total,
          ),
      ],
      total: total,
      payments: [
        if (channel != 'loan') (method: channel, amount: total - changeDue),
      ],
      cashReceived: cashReceived,
      changeDue: changeDue,
      sections: [
        if (loanCustomer != null && loanCustomer.trim().isNotEmpty)
          ReceiptSection(
            title: 'Account',
            // Boxed off wherever a design can: a customer walking out owing
            // money should not have to hunt for the figure.
            emphasise: true,
            rows: [
              (label: 'Customer', value: loanCustomer),
              (
                label: 'Balance carried',
                value: '${PosConfig.instance.profile.currency} '
                    '${NumberFormat('#,##0').format(loanBalance)}'
              ),
            ],
          ),
      ],
      reprint: reprint,
    );
  }
}

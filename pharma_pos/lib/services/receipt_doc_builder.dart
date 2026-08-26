import 'package:intl/intl.dart';
import 'package:theye_receipts/theye_receipts.dart';

import '../config/pos_config.dart';
import '../models/models.dart';

/// Turns this pharmacy's sale into the shape the twenty shared designs read.
///
/// The whole of what makes a pharmacy receipt a pharmacy receipt lives here —
/// the batch and expiry under each medicine, the dispensing pharmacist, the
/// loan balance. The designs know none of it: they render whatever notes and
/// sections they are handed, which is why adding something here puts it on all
/// twenty at once.
class ReceiptDocBuilder {
  ReceiptDocBuilder._();

  static final _expiry = DateFormat('MM/yyyy');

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
    double? subtotal,
    double discount = 0,
    List<({String channel, double amount})> splitLines = const [],
    String? loanCustomer,
    double loanBalance = 0,
    String pharmacist = '',
    String prescriptionNo = '',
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
            // The line a pharmacy is required to be able to produce when a
            // batch is recalled. It belongs against the medicine it describes,
            // not in a block at the foot.
            note: _batchLine(it.product),
          ),
      ],
      subtotal: subtotal,
      discount: discount,
      total: total,
      payments: [
        if (splitLines.isEmpty && channel != 'loan')
          (method: channel, amount: total - changeDue)
        else
          for (final s in splitLines) (method: s.channel, amount: s.amount),
      ],
      cashReceived: cashReceived,
      changeDue: changeDue,
      sections: [
        if (pharmacist.isNotEmpty || prescriptionNo.isNotEmpty)
          ReceiptSection(title: 'Dispensed by', rows: [
            if (pharmacist.isNotEmpty) (label: 'Pharmacist', value: pharmacist),
            if (prescriptionNo.isNotEmpty)
              (label: 'Prescription', value: prescriptionNo),
          ]),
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

  /// Batch and expiry, and only what the product actually carries.
  static String _batchLine(Product p) {
    final bits = [
      if (p.batchNo.trim().isNotEmpty) 'Batch ${p.batchNo.trim()}',
      if (p.expiryDate != null) 'exp ${_expiry.format(p.expiryDate!)}',
    ];
    return bits.join('  ');
  }
}

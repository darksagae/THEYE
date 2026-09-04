import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_receipts/theye_receipts.dart';

import '../db/restaurant_manager_database.dart';

/// Turns a ticket into the shape the twenty shared designs read.
///
/// What makes a restaurant bill a restaurant bill lives here: the table it is
/// for, whether it was eaten in or taken away, the kitchen note against a
/// line, and — the one a shop receipt never has — a bill that is part paid
/// because a table is splitting it. The designs know none of that; they render
/// whatever notes and sections they are handed.
class BillBuilder {
  BillBuilder._();

  static Future<ReceiptCompany> company() async {
    final p = PosConfig.instance.profile;
    final logo = await PosConfig.instance.logoBytes();
    return ReceiptCompany(
      name: p.companyName,
      tagline: p.tagline,
      addressLine: p.address,
      phone: p.phonePrimary,
      email: p.email,
      currency: p.currency,
      tin: p.taxId,
      // theye_pos has no separate "do you charge VAT" flag the way the older
      // tills do; a rate above zero is what says the house is registered.
      taxEnabled: p.vatRate > 0 && p.taxId.trim().isNotEmpty,
      vatRate: p.vatRate,
      logo: (logo == null || logo.isEmpty) ? null : logo,
      footerNote: p.receiptFooter,
    );
  }

  /// [outstanding] is what is still owed after the payments taken so far. A
  /// bill handed to a table mid-split has to say what is left, or somebody
  /// pays the whole thing twice.
  static Future<ReceiptDoc> bill({
    required Map<String, Object?> order,
    required List<Map<String, Object?>> lines,
    required List<Map<String, Object?>> payments,
    required double total,
    required double outstanding,
    String operator = '',
    bool reprint = false,
  }) async {
    final kind = (order['kind'] ?? '') as String;
    final table = (order['table_label'] ?? '') as String;
    final address = ((order['delivery_address'] ?? '') as String).trim();
    final phone = ((order['customer_phone'] ?? '') as String).trim();
    final agent = ((order['delivery_agent'] ?? '') as String).trim();
    final fee = ((order['delivery_fee'] ?? 0) as num).toDouble();

    return ReceiptDoc(
      company: await company(),
      // Not "RECEIPT" while anything is still owed. A bill is what the table
      // is shown before they pay, and calling it a receipt invites somebody to
      // file it as proof of payment.
      title: outstanding <= 0 ? 'RECEIPT' : 'BILL',
      number: (order['ticket_no'] ?? '') as String,
      at: DateTime.now(),
      operator: operator,
      station: RestaurantDatabase.kindLabel(kind),
      customer: table,
      lines: [
        for (final l in lines)
          ReceiptLine(
            name: (l['name'] ?? '') as String,
            qty: ((l['quantity'] ?? 0) as num).toDouble(),
            unitPrice: ((l['unit_price'] ?? 0) as num).toDouble(),
            total: ((l['unit_price'] ?? 0) as num).toDouble() *
                ((l['quantity'] ?? 0) as num).toDouble(),
            // "no chilli", "well done". It belongs against the dish, and a
            // diner checking the bill is looking for exactly this.
            note: ((l['note'] ?? '') as String).trim(),
          ),
      ],
      total: total,
      payments: [
        for (final p in payments)
          (
            method: (p['method'] ?? '') as String,
            amount: ((p['amount'] ?? 0) as num).toDouble(),
          ),
      ],
      sections: [
        ReceiptSection(title: 'Table', rows: [
          if (table.isNotEmpty) (label: 'Table', value: table),
          (label: 'Service', value: RestaurantDatabase.kindLabel(kind)),
        ]),
        // A delivery's total is more than its dishes add up to, and a customer
        // checking the arithmetic on their own bill has to be able to find the
        // difference. Shown as its own section rather than smuggled into the
        // line items, where it would read as something the kitchen cooked.
        if (kind == 'delivery')
          ReceiptSection(title: 'Delivery', rows: [
            if (address.isNotEmpty) (label: 'To', value: address),
            if (phone.isNotEmpty) (label: 'Phone', value: phone),
            if (agent.isNotEmpty) (label: 'Rider', value: agent),
            (
              label: 'Delivery fee',
              value: '${PosConfig.instance.profile.currency} '
                  '${NumberFormat('#,##0').format(fee)}',
            ),
          ]),
        if (outstanding > 0)
          ReceiptSection(
            title: 'Still to pay',
            // Boxed off wherever a design can. A part-paid bill that looks
            // settled is how a table walks out owing money.
            emphasise: true,
            rows: [
              (
                label: 'Outstanding',
                // Grouped like every other figure on the page. "UGX 90000"
                // beside "190,000" reads as a different kind of number.
                value: '${PosConfig.instance.profile.currency} '
                    '${NumberFormat('#,##0').format(outstanding)}'
              ),
            ],
          ),
      ],
      reprint: reprint,
    );
  }

  /// The bill as bytes, in whichever of the twenty designs the house chose.
  static Future<List<int>> render(ReceiptDoc doc) => ReceiptPdfs.render(
        ReceiptFormatCatalog.byName(PosConfig.instance.profile.receiptFormat),
        doc,
      );
}

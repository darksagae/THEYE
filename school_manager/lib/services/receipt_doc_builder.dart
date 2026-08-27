import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_receipts/theye_receipts.dart';

import '../db/school_manager_database.dart';

/// Turns a fee payment into the shape the twenty shared designs read.
///
/// The whole of what makes a school receipt a school receipt lives here —
/// the student details, the fee breakdown, the term and balance. The designs
/// know none of it: they render whatever sections they are handed, which is
/// why adding something here puts it on all twenty at once.
class ReceiptDocBuilder {
  ReceiptDocBuilder._();

  static final _number = NumberFormat('#,##0');
  static final _date = DateFormat('dd/MM/yyyy');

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

  static Future<ReceiptDoc> feePayment({
    required String receiptNo,
    required DateTime at,
    required String operator,
    required String studentName,
    required String studentAdmissionNo,
    required double amount,
    required String method,
    required String term,
    required double feeDue,
    required double feePaid,
    List<({String name, double amount})> feeItems = const [],
    bool reprint = false,
  }) async {
    final balance = feeDue - feePaid;

    return ReceiptDoc(
      company: await company(),
      title: 'FEES RECEIPT',
      number: receiptNo,
      at: at,
      operator: operator,
      station: method,
      customer: studentName,
      lines: [
        for (final item in feeItems)
          ReceiptLine(
            name: item.name,
            qty: 1,
            unitPrice: item.amount,
            total: item.amount,
          ),
      ],
      total: amount,
      payments: [
        (method: method, amount: amount),
      ],
      sections: [
        ReceiptSection(title: 'Student', rows: [
          (label: 'Name', value: studentName),
          (label: 'Admission', value: studentAdmissionNo),
          if (term.isNotEmpty) (label: 'Term', value: term),
        ]),
        ReceiptSection(
          title: 'Balance',
          emphasise: balance > 0,
          rows: [
            (label: 'Total due', value: '${PosConfig.instance.profile.currency} ${_number.format(feeDue)}'),
            (label: 'Paid today', value: '${PosConfig.instance.profile.currency} ${_number.format(feePaid)}'),
            (label: 'Outstanding', value: '${PosConfig.instance.profile.currency} ${_number.format(balance)}'),
          ],
        ),
      ],
      reprint: reprint,
    );
  }
}

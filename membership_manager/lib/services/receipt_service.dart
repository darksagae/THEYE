import 'dart:typed_data';

import 'package:printing/printing.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_receipts/theye_receipts.dart';

import 'receipt_doc_builder.dart';

/// Membership receipts in whichever of the twenty designs was chosen.
class ReceiptService {
  ReceiptService._();

  /// The membership receipt, in whichever of the twenty designs was chosen.
  ///
  /// The choice lives in `profile.receiptFormat` and is set under Settings.
  static Future<Uint8List> build({
    required String receiptNo,
    required DateTime at,
    required String operator,
    required String memberName,
    required double amount,
    required String method,
    required double duTotal,
    required double duPaid,
    bool reprint = false,
  }) async {
    final doc = await ReceiptDocBuilder.membershipPayment(
      receiptNo: receiptNo,
      at: at,
      operator: operator,
      memberName: memberName,
      amount: amount,
      method: method,
      duTotal: duTotal,
      duPaid: duPaid,
      reprint: reprint,
    );
    return ReceiptPdfs.render(
      ReceiptFormatCatalog.byName(PosConfig.instance.profile.receiptFormat),
      doc,
    );
  }

  static Future<void> print(Uint8List bytes) =>
      Printing.layoutPdf(onLayout: (_) => bytes);
}

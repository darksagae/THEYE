import 'dart:typed_data';

import 'package:printing/printing.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_receipts/theye_receipts.dart';

import 'receipt_doc_builder.dart';

/// Fee receipts in whichever of the twenty designs was chosen.
class ReceiptService {
  ReceiptService._();

  /// The fee receipt, in whichever of the twenty designs was chosen.
  ///
  /// The choice lives in `profile.receiptFormat` and is set under Settings.
  static Future<Uint8List> build({
    required String receiptNo,
    required DateTime at,
    required String operator,
    required String name,
    required double amount,
    required String method,
    required double feeDue,
    required double feePaid,
    List<({String name, double amount})> feeItems = const [],
    bool reprint = false,
  }) async {
    final doc = await ReceiptDocBuilder.feePayment(
      receiptNo: receiptNo,
      at: at,
      operator: operator,
      name: name,
      amount: amount,
      method: method,
      feeDue: feeDue,
      feePaid: feePaid,
      feeItems: feeItems,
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

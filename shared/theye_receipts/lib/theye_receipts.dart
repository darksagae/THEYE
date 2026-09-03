/// Twenty selectable receipt designs, shared by every THEYE till.
///
/// A till builds a [ReceiptDoc] from its own sale and hands it to
/// [ReceiptPdfs.render] with the design the shop chose in settings. The design
/// decides arrangement, emphasis and paper; it never decides what the customer
/// is told.
library;

export 'src/parts.dart' show Parts;
export 'src/receipt_doc.dart';
export 'src/receipt_format.dart';
export 'src/receipt_pdfs.dart';

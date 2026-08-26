import 'dart:typed_data';

/// One line on a receipt.
class ReceiptLine {
  const ReceiptLine({
    required this.name,
    required this.qty,
    required this.unitPrice,
    required this.total,
    this.note = '',
    this.unit = '',
  });

  final String name;
  final double qty;
  final double unitPrice;
  final double total;

  /// Printed under the name where a design has room. This is where a till puts
  /// what only it knows — a pharmacy's batch and expiry, a butcher's weight,
  /// a workshop's job number.
  final String note;

  /// 'kg', 'ltr', 'pc'. Empty for a plain count.
  final String unit;
}

/// A labelled pair in a block the till adds for itself.
typedef ReceiptRow = ({String label, String value});

/// A block of rows a particular till needs and the others do not.
///
/// The reason this exists rather than a field per till: twenty designs times
/// four tills is eighty places to forget something. A design renders whatever
/// sections it is handed, so a till adding a block gets it on all twenty
/// designs at once, and a design added later carries every till's block
/// without being told about any of them.
class ReceiptSection {
  const ReceiptSection({required this.title, required this.rows, this.emphasise = false});
  final String title;
  final List<ReceiptRow> rows;

  /// Boxed or ruled off where the design has a way to do that. For the block a
  /// customer must not miss — a loan balance, a controlled-drug record.
  final bool emphasise;
}

/// How a sale was paid for. More than one row means a split payment.
typedef ReceiptPayment = ({String method, double amount});

/// Who is printing, taken once so a design never reaches for global state.
class ReceiptCompany {
  const ReceiptCompany({
    required this.name,
    this.tagline = '',
    this.addressLine = '',
    this.phone = '',
    this.email = '',
    this.currency = 'UGX',
    this.tin = '',
    this.trn = '',
    this.taxEnabled = false,
    this.vatRate = 0,
    this.logo,
    this.footerNote = '',
  });

  final String name, tagline, addressLine, phone, email, currency, tin, trn;

  /// A shop that did not say it charges VAT never has tax mentioned on its
  /// receipt — not a zero, not a line, nothing.
  final bool taxEnabled;
  final double vatRate;
  final Uint8List? logo;

  /// The shop's own words at the foot — returns policy, opening hours.
  final String footerNote;

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (parts.isEmpty) return 'CO';
    return parts.take(2).map((w) => w[0].toUpperCase()).join();
  }
}

/// Everything a receipt says, in one object.
///
/// Deliberately plain data with no dependency on any till's models. Each till
/// converts its own sale into this, which is what lets one catalogue of
/// designs serve the shop, the pharmacy, the agrovet and the restaurant
/// without any of them knowing about the others.
class ReceiptDoc {
  const ReceiptDoc({
    required this.company,
    required this.title,
    required this.number,
    required this.at,
    required this.operator,
    required this.lines,
    required this.total,
    this.station = '',
    this.customer = '',
    this.subtotal,
    this.discount = 0,
    this.payments = const [],
    this.cashReceived = 0,
    this.changeDue = 0,
    this.sections = const [],
    this.notes = const [],
    this.reprint = false,
  });

  final ReceiptCompany company;

  /// 'SALES RECEIPT', 'TAX INVOICE', 'BILL'. What the document is.
  final String title;

  final String number;
  final DateTime at;
  final String operator;
  final String station;
  final String customer;

  final List<ReceiptLine> lines;
  final double? subtotal;
  final double discount;
  final double total;

  final List<ReceiptPayment> payments;
  final double cashReceived, changeDue;

  final List<ReceiptSection> sections;
  final List<String> notes;

  /// A second copy of a receipt already given out. Said on the face of it,
  /// because a reprint that looks identical to the original is how the same
  /// sale gets banked twice.
  final bool reprint;

  double get itemCount => lines.fold(0.0, (a, l) => a + l.qty);

  double get lineSubtotal =>
      subtotal ?? lines.fold(0.0, (a, l) => a + l.total);

  /// VAT backed out of the total rather than added to it: the price on a
  /// Ugandan shelf already carries it.
  double get vat => company.taxEnabled && company.vatRate > 0
      ? total * company.vatRate / (100 + company.vatRate)
      : 0.0;

  bool get showsTax => company.taxEnabled && company.vatRate > 0;

  /// What the QR carries: enough to find the sale in the books, and the slot a
  /// URA EFRIS verification URL drops into when that is wired up.
  String get verificationPayload => [
        company.name,
        if (company.taxEnabled && company.tin.trim().isNotEmpty) 'TIN:${company.tin}',
        'RCP:$number',
        at.toIso8601String(),
        '${company.currency} ${total.round()}',
      ].join('|');
}

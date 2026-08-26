/// What a design is printed on.
///
/// The reason twenty receipt designs are possible at all. An 80 mm roll is
/// forty-eight monospaced characters wide, and twenty genuinely different
/// layouts do not fit in that — past about eight you are only changing the
/// separator line. Widening the range of paper is what makes the rest real
/// rather than decorative.
enum ReceiptPaper {
  /// The standard till roll. Ten of the twenty.
  roll80,

  /// Narrow roll, thirty-two characters. What a handheld or a mobile printer
  /// takes, which is what a market trader or a delivery rider carries.
  roll58,

  /// Half a sheet. For a shop printing to the office inkjet rather than a
  /// thermal head, and the smallest thing that can hold a real letterhead.
  a5,

  /// Full sheet, for the customer who needs a document their accountant will
  /// accept.
  a4,
}

enum ReceiptFormatId {
  // ---- 80 mm thermal ----
  classicRoll,
  compactRoll,
  boldTotal,
  ruledSections,
  minimalRoll,
  starBorder,
  indentedItems,
  taxForward,
  merchantCopy,
  qrFooter,
  // ---- 58 mm thermal ----
  narrowClassic,
  narrowCompact,
  narrowStacked,
  narrowQr,
  // ---- A5 ----
  halfSheet,
  halfSheetBoxed,
  halfSheetLetterhead,
  halfSheetTable,
  // ---- A4 ----
  fullTaxInvoice,
  fullLetterhead,
}

class ReceiptFormatInfo {
  const ReceiptFormatInfo({
    required this.id,
    required this.title,
    required this.paper,
    required this.description,
  });

  final ReceiptFormatId id;
  final String title;
  final ReceiptPaper paper;
  final String description;

  String get paperLabel => switch (paper) {
        ReceiptPaper.roll80 => '80 mm roll',
        ReceiptPaper.roll58 => '58 mm roll',
        ReceiptPaper.a5 => 'A5 half sheet',
        ReceiptPaper.a4 => 'A4 sheet',
      };
}

/// The twenty designs a shop chooses from, and what each is for.
///
/// Ten on the standard till roll, four on the narrow roll a handheld takes,
/// four on A5 for a shop with an office printer, two on A4 for a customer who
/// needs something their accountant will accept.
class ReceiptFormatCatalog {
  ReceiptFormatCatalog._();

  static const List<ReceiptFormatInfo> all = [
    // ---------------------------------------------------------- 80 mm roll
    ReceiptFormatInfo(
      id: ReceiptFormatId.classicRoll,
      title: 'Classic till roll',
      paper: ReceiptPaper.roll80,
      description:
          'The default. Centred letterhead, four-column items, double rules '
          'between sections, QR at the foot.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.compactRoll,
      title: 'Compact',
      paper: ReceiptPaper.roll80,
      description:
          'Same information, roughly a third less roll. For a busy counter '
          'that gets through a box of rolls a week.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.boldTotal,
      title: 'Bold total',
      paper: ReceiptPaper.roll80,
      description:
          'The amount due set large and reversed out, so it reads across a '
          'counter without being picked up.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.ruledSections,
      title: 'Ruled sections',
      paper: ReceiptPaper.roll80,
      description:
          'Every block titled and boxed. The easiest to read back when a '
          'customer queries a line a week later.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.minimalRoll,
      title: 'Minimal',
      paper: ReceiptPaper.roll80,
      description: 'No rules, no boxes. Whitespace does the separating.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.starBorder,
      title: 'Star border',
      paper: ReceiptPaper.roll80,
      description:
          'Asterisk rules instead of drawn lines. Prints cleanly on a worn '
          'thermal head where a solid rule comes out grey.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.indentedItems,
      title: 'Indented items',
      paper: ReceiptPaper.roll80,
      description:
          'Each item on its own line with the money indented beneath. Long '
          'product names stay readable instead of wrapping into the columns.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.taxForward,
      title: 'Tax forward',
      paper: ReceiptPaper.roll80,
      description:
          'TIN in the header and the VAT split shown before the total. For a '
          'shop whose customers claim the tax back.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.merchantCopy,
      title: 'Customer + merchant copy',
      paper: ReceiptPaper.roll80,
      description:
          'Prints twice on one length of roll with a tear line between, and '
          'the second copy marked MERCHANT COPY. For sales that get signed.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.qrFooter,
      title: 'Large QR',
      paper: ReceiptPaper.roll80,
      description:
          'Verification QR set large at the foot, for a customer photographing '
          'the receipt rather than keeping it.',
    ),
    // ---------------------------------------------------------- 58 mm roll
    ReceiptFormatInfo(
      id: ReceiptFormatId.narrowClassic,
      title: 'Narrow classic',
      paper: ReceiptPaper.roll58,
      description:
          'The classic layout at thirty-two characters, for a handheld or '
          'mobile printer.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.narrowCompact,
      title: 'Narrow compact',
      paper: ReceiptPaper.roll58,
      description: 'The shortest receipt here. Item, total, change, done.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.narrowStacked,
      title: 'Narrow stacked',
      paper: ReceiptPaper.roll58,
      description:
          'Name on one line, quantity and money on the next. Nothing is '
          'squeezed, which matters most on the narrow roll.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.narrowQr,
      title: 'Narrow with QR',
      paper: ReceiptPaper.roll58,
      description: 'Narrow roll, verification QR kept.',
    ),
    // ---------------------------------------------------------------- A5
    ReceiptFormatInfo(
      id: ReceiptFormatId.halfSheet,
      title: 'Half sheet',
      paper: ReceiptPaper.a5,
      description:
          'For a shop printing to an office printer. Room for a proper '
          'letterhead and an itemised table.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.halfSheetBoxed,
      title: 'Half sheet boxed',
      paper: ReceiptPaper.a5,
      description: 'Half sheet with every block framed and a totals panel.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.halfSheetLetterhead,
      title: 'Half sheet letterhead',
      paper: ReceiptPaper.a5,
      description:
          'Logo and company block across the top, the sale beneath. Reads as '
          'stationery rather than as a till slip.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.halfSheetTable,
      title: 'Half sheet table',
      paper: ReceiptPaper.a5,
      description:
          'A ruled table with a header band, closest to a small invoice.',
    ),
    // ---------------------------------------------------------------- A4
    ReceiptFormatInfo(
      id: ReceiptFormatId.fullTaxInvoice,
      title: 'A4 tax invoice',
      paper: ReceiptPaper.a4,
      description:
          'Full sheet with the VAT split, TIN and a signature line. What a '
          'business customer hands their accountant.',
    ),
    ReceiptFormatInfo(
      id: ReceiptFormatId.fullLetterhead,
      title: 'A4 letterhead',
      paper: ReceiptPaper.a4,
      description:
          'Full sheet on the company letterhead, for an account customer or '
          'an emailed copy.',
    ),
  ];

  static ReceiptFormatInfo infoFor(ReceiptFormatId id) =>
      all.firstWhere((f) => f.id == id);

  static ReceiptFormatId byName(String name) => ReceiptFormatId.values
      .firstWhere((f) => f.name == name, orElse: () => ReceiptFormatId.classicRoll);

  static List<ReceiptFormatInfo> onPaper(ReceiptPaper paper) =>
      all.where((f) => f.paper == paper).toList();
}

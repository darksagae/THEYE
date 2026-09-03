// Renders every receipt design so they can be looked at rather than described.
//
//   dart run tool/render_receipts.dart [outDir]
//
// The sale below is deliberately awkward: a long product name, a line with a
// note under it, a split payment, change due, and a till-specific section —
// the four things a design is most likely to render badly.

import 'dart:io';

import 'package:theye_receipts/theye_receipts.dart';

Future<void> main(List<String> args) async {
  final out = Directory(args.isEmpty ? 'build/receipt_samples' : args.first);
  if (!out.existsSync()) out.createSync(recursive: true);

  final doc = ReceiptDoc(
    company: const ReceiptCompany(
      name: 'Nakawa Family Pharmacy',
      tagline: 'Open seven days',
      addressLine: 'Shop 4, Nakawa Market, Kampala',
      phone: '+256 772 445 189',
      email: 'counter@nakawapharmacy.ug',
      tin: '1002345678',
      taxEnabled: true,
      vatRate: 18,
      footerNote: 'Goods once sold are not returnable without a receipt.',
    ),
    title: 'SALES RECEIPT',
    number: 'RCP-0041782',
    at: DateTime(2026, 8, 26, 14, 32),
    operator: 'Achen G.',
    station: 'counter 2',
    customer: 'Ssekandi Robert',
    lines: [
      ReceiptLine(
        name: 'Amoxicillin 500mg capsules',
        qty: 21,
        unitPrice: 850,
        total: 17850,
        note: 'Batch AMX-2291  exp 03/2028',
      ),
      ReceiptLine(name: 'Paracetamol 500mg', qty: 20, unitPrice: 200, total: 4000),
      ReceiptLine(
        name: 'Blood pressure monitor, upper arm, digital',
        qty: 1,
        unitPrice: 145000,
        total: 145000,
      ),
      ReceiptLine(name: 'Surgical spirit', qty: 2, unitPrice: 6500, total: 13000, unit: 'ltr'),
    ],
    subtotal: 179850,
    discount: 2850,
    total: 177000,
    payments: [
      (method: 'mobile money', amount: 100000),
      (method: 'cash', amount: 80000),
    ],
    cashReceived: 80000,
    changeDue: 3000,
    sections: const [
      ReceiptSection(
        title: 'Dispensed by',
        rows: [
          (label: 'Pharmacist', value: 'Achen Grace, PSU/4471'),
          (label: 'Prescription', value: 'PRX-88120'),
        ],
      ),
      ReceiptSection(
        title: 'Account',
        emphasise: true,
        rows: [(label: 'Balance carried', value: 'UGX 42,000')],
      ),
    ],
    notes: ['Thank you for shopping with us'],
  );

  for (final f in ReceiptFormatCatalog.all) {
    final bytes = await ReceiptPdfs.render(f.id, doc);
    final file = File('${out.path}/${f.id.name}.pdf');
    await file.writeAsBytes(bytes);
    stdout.writeln('${f.id.name.padRight(22)} ${f.paperLabel.padRight(14)} '
        '${bytes.length.toString().padLeft(6)} bytes');
  }
  stdout.writeln('\n${ReceiptFormatCatalog.all.length} designs -> ${out.path}');
}

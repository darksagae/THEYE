import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:printing/printing.dart';

import 'glass_ui.dart';

/// Shows a finished receipt on screen. Printing is a deliberate second tap,
/// not a side effect of completing the sale — the worker reads the paper
/// first, and can reopen it from the terminal or the sales ledger any time.
Future<void> showReceiptPreview(
  BuildContext context, {
  required Uint8List bytes,
  required String receiptNo,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => GlassDialog(
      icon: FontAwesomeIcons.receipt,
      title: 'Receipt $receiptNo',
      width: 420,
      content: _ReceiptPaper(bytes: bytes),
      actions: [
        GlassDialogButton(
          label: 'Close',
          onPressed: () => Navigator.of(ctx).pop(),
        ),
        GlassDialogButton(
          label: 'Print receipt',
          icon: FontAwesomeIcons.print,
          primary: true,
          onPressed: () async {
            try {
              await Printing.layoutPdf(onLayout: (_) => bytes);
            } catch (e) {
              if (ctx.mounted) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(content: Text('Could not open print dialog: $e')),
                );
              }
            }
          },
        ),
      ],
    ),
  );
}

/// The receipt itself, rasterised from the PDF so what is on screen is exactly
/// what the thermal roll will say.
class _ReceiptPaper extends StatefulWidget {
  final Uint8List bytes;

  const _ReceiptPaper({required this.bytes});

  @override
  State<_ReceiptPaper> createState() => _ReceiptPaperState();
}

class _ReceiptPaperState extends State<_ReceiptPaper> {
  late final Future<List<Uint8List>> _pages = _raster();

  Future<List<Uint8List>> _raster() async {
    final out = <Uint8List>[];
    await for (final page in Printing.raster(widget.bytes, dpi: 160)) {
      out.add(await page.toPng());
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final maxH = MediaQuery.sizeOf(context).height * 0.55;
    return FutureBuilder<List<Uint8List>>(
      future: _pages,
      builder: (_, snap) {
        if (snap.hasError) {
          return const SizedBox(
            height: 120,
            child: Center(
              child: Text('Could not render this receipt',
                  style: TextStyle(color: Colors.white54)),
            ),
          );
        }
        if (!snap.hasData) {
          return const SizedBox(
            height: 120,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxH),
          child: SingleChildScrollView(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                boxShadow: const [
                  BoxShadow(color: Colors.black45, blurRadius: 18),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final png in snap.data!)
                    Image.memory(
                      png,
                      fit: BoxFit.fitWidth,
                      width: double.infinity,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

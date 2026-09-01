import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/pos_config.dart';
import '../services/receipt_delivery.dart';
import 'package:theye_ui/theme.dart';

/// Open the "send this receipt" sheet: e-mail it, SMS it, or share the PDF.
/// [buildPdf] is called lazily so the PDF is only rendered when actually sent.
Future<void> showSendReceiptSheet(
  BuildContext context, {
  required String receiptNo,
  required Future<Uint8List> Function() buildPdf,
  required String smsText,
  String? presetContact,
}) =>
    showDialog(
      context: context,
      builder: (_) => _SendReceiptSheet(
        receiptNo: receiptNo,
        buildPdf: buildPdf,
        smsText: smsText,
        presetContact: presetContact,
      ),
    );

class _SendReceiptSheet extends StatefulWidget {
  final String receiptNo;
  final Future<Uint8List> Function() buildPdf;
  final String smsText;
  final String? presetContact;

  const _SendReceiptSheet({
    required this.receiptNo,
    required this.buildPdf,
    required this.smsText,
    this.presetContact,
  });

  @override
  State<_SendReceiptSheet> createState() => _SendReceiptSheetState();
}

class _SendReceiptSheetState extends State<_SendReceiptSheet> {
  late String _method = _initialMethod();
  late final _contact = TextEditingController(text: widget.presetContact ?? '');
  bool _busy = false;

  String _initialMethod() {
    final p = PosConfig.instance.profile;
    if (p.emailConfigured) return 'email';
    if (p.smsConfigured) return 'sms';
    return 'share';
  }

  @override
  void dispose() {
    _contact.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _busy = true);
    String? result;
    try {
      final pdf = await widget.buildPdf();
      final file = '${widget.receiptNo}.pdf';
      switch (_method) {
        case 'share':
          await ReceiptDelivery.share(pdf, file);
          break;
        case 'email':
          result = await ReceiptDelivery.email(
            to: _contact.text,
            subject: 'Receipt ${widget.receiptNo}',
            body: widget.smsText,
            pdf: pdf,
            filename: file,
          );
          break;
        case 'sms':
          result = await ReceiptDelivery.sms(
              to: _contact.text, text: widget.smsText);
          break;
      }
    } catch (e) {
      result = 'Could not send: $e';
    }
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result ?? 'Receipt ${widget.receiptNo} sent')));
  }

  @override
  Widget build(BuildContext context) {
    final needsContact = _method != 'share';
    return GlassDialog(
      icon: FontAwesomeIcons.paperPlane,
      title: 'Send ${widget.receiptNo}',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(
                  value: 'email',
                  label: Text('E-mail'),
                  icon: Icon(Icons.email_outlined)),
              ButtonSegment(
                  value: 'sms',
                  label: Text('SMS'),
                  icon: Icon(Icons.sms_outlined)),
              ButtonSegment(
                  value: 'share',
                  label: Text('Share'),
                  icon: Icon(Icons.ios_share)),
            ],
            selected: {_method},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _method = s.first),
          ),
          const SizedBox(height: 14),
          if (needsContact)
            GlassField(
              controller: _contact,
              label: _method == 'email' ? 'Customer e-mail' : 'Customer phone',
              autofocus: true,
              keyboardType: _method == 'email'
                  ? TextInputType.emailAddress
                  : TextInputType.phone,
            )
          else
            Text(
              'Save the PDF or share it to WhatsApp, e-mail or any app.',
              style: TextStyle(color: GlassLiquidTheme.textSecondary, fontSize: 13),
            ),
          const SizedBox(height: 6),
          _hint(),
        ],
      ),
      actions: [
        GlassDialogButton(
            label: 'Cancel', onPressed: () => Navigator.pop(context)),
        GlassDialogButton(
          primary: true,
          label: _busy ? 'Sending…' : 'Send',
          icon: FontAwesomeIcons.paperPlane,
          onPressed: _busy ? null : _send,
        ),
      ],
    );
  }

  Widget _hint() {
    final p = PosConfig.instance.profile;
    final msg = switch (_method) {
      'email' when !p.emailConfigured =>
        'E-mail sending is not set up yet — Settings → Receipt delivery.',
      'sms' when !p.smsConfigured =>
        'SMS sending is not set up yet — Settings → Receipt delivery.',
      _ => null,
    };
    if (msg == null) return const SizedBox.shrink();
    return Text(msg,
        style: const TextStyle(color: Colors.orangeAccent, fontSize: 11));
  }
}

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/pos_config.dart';
import 'login_screen.dart';
import 'package:theye_ui/theme.dart';

/// First-run questionnaire — same shell as the Car Sales System wizard, but a
/// POS prints receipts (not invoices), so instead of invoice formats it asks
/// the barcode questions and the receipt footer.
class SetupWizardScreen extends StatefulWidget {
  const SetupWizardScreen({super.key});

  @override
  State<SetupWizardScreen> createState() => _SetupWizardScreenState();
}

class _SetupWizardScreenState extends State<SetupWizardScreen> {
  final _p = PosConfig.instance.profile;
  int _step = 0;
  final _identityKey = GlobalKey<FormState>();

  static const _steps = [
    'Welcome',
    'Company identity',
    'Logo',
    'Login image',
    'Offline / Online',
    'Barcode devices',
    'Receipt',
    'VAT & tax',
    'Control center',
    'Website',
    'Finish',
  ];

  bool _validate() {
    switch (_step) {
      case 1:
        return _identityKey.currentState?.validate() ?? false;
      case 2:
        if (_p.logoPath.isEmpty) {
          _toast('Upload your company logo — it prints on every receipt.');
          return false;
        }
        return true;
      case 3:
        if (_p.loginImagePath.isEmpty) {
          _toast(
            'Upload a login image for the left side of the sign-in screen.',
          );
          return false;
        }
        return true;
      case 7:
        // A shop that says it charges VAT must say under which number.
        if (_p.taxEnabled && _p.tin.trim().isEmpty) {
          _toast('Enter your TIN — it must appear on a VAT receipt.');
          return false;
        }
        return true;
      case 9:
        if (_p.websiteEnabled && _p.websiteDomain.trim().isEmpty) {
          _toast('Enter the domain name you want, or answer No.');
          return false;
        }
        return true;
      default:
        return true;
    }
  }

  Future<void> _next() async {
    if (!_validate()) return;
    if (_step < _steps.length - 1) {
      setState(() => _step++);
      await PosConfig.instance.save();
    }
  }

  Future<void> _finish() async {
    _p.setupComplete = true;
    await PosConfig.instance.save();
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
    labelText: label,
    hintText: hint,
    border: const OutlineInputBorder(),
  );

  @override
  Widget build(BuildContext context) {
    final last = _step == _steps.length - 1;
    return Scaffold(
      backgroundColor: const Color(0xFF0E1116),
      body: Row(
        children: [
          Container(
            width: 220,
            color: const Color(0xFF141922),
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    'THEYE Setup',
                    style: TextStyle(
                      color: GlassLiquidTheme.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(20, 4, 20, 16),
                  child: Text(
                    'Agri POS',
                    style: TextStyle(color: GlassLiquidTheme.textTertiary, fontSize: 12),
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (var i = 0; i < _steps.length; i++)
                        ListTile(
                          dense: true,
                          leading: Icon(
                            i < _step
                                ? Icons.check_circle
                                : (i == _step
                                      ? Icons.radio_button_checked
                                      : Icons.radio_button_off),
                            size: 18,
                            color: i < _step
                                ? Colors.greenAccent
                                : (i == _step
                                      ? Colors.lightBlueAccent
                                      : GlassLiquidTheme.borderSubtle),
                          ),
                          title: Text(
                            _steps[i],
                            style: TextStyle(
                              fontSize: 13,
                              color: i == _step ? GlassLiquidTheme.textPrimary : GlassLiquidTheme.textTertiary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              children: [
                Expanded(child: _content()),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: _step == 0
                            ? null
                            : () => setState(() => _step--),
                        child: const Text('Back'),
                      ),
                      ElevatedButton(
                        onPressed: last ? _finish : _next,
                        child: Text(last ? 'Finish & launch' : 'Continue'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _shell(String title, String subtitle, Widget child) =>
      SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: GlassLiquidTheme.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: const TextStyle(color: Colors.white60, fontSize: 13),
              ),
              const SizedBox(height: 24),
              child,
            ],
          ),
        ),
      );

  Widget _content() {
    switch (_step) {
      case 0:
        return _shell(
          'Welcome to your Agri POS',
          'Powered by 7VoidLabs · software.7void.uk',
          Text(
            'Answer a few questions so the POS carries your company name, '
            'logo and receipt details. Simple, fast, straight to the point — '
            'you can change everything later in Settings.\n\n'
            'The default manager login is  manager / manager  — change it '
            'immediately under Staff Shifts after first login.',
            style: TextStyle(color: GlassLiquidTheme.textSecondary, height: 1.5),
          ),
        );
      case 1:
        return _shell(
          'Company identity',
          'Shown on screens and printed on every receipt.',
          Form(
            key: _identityKey,
            child: Column(
              children: [
                TextFormField(
                  initialValue: _p.companyName,
                  decoration: _dec(
                    'Company name',
                    hint: 'e.g. Green Harvest Agro Supplies',
                  ),
                  validator: PosConfig.validateCompanyName,
                  onChanged: (v) => _p.companyName = v.trim(),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: _p.addressLine,
                  decoration: _dec('Address', hint: 'Town, street or P.O. Box'),
                  onChanged: (v) => _p.addressLine = v.trim(),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: _p.phone1,
                        decoration: _dec('Phone', hint: '+256 ...'),
                        validator: (v) => (v ?? '').trim().isEmpty
                            ? 'Phone is required'
                            : null,
                        onChanged: (v) => _p.phone1 = v.trim(),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        initialValue: _p.email,
                        decoration: _dec('E-mail (optional)'),
                        onChanged: (v) => _p.email = v.trim(),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      case 2:
        return _shell(
          'Company logo',
          'Printed at the top of every receipt. ${PosConfig.logoSpec}',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 160,
                height: 160,
                decoration: BoxDecoration(
                  color: Colors.white10,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: GlassLiquidTheme.borderSubtle),
                ),
                child: _p.logoPath.isNotEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(10),
                        child: Image.file(
                          File(_p.logoPath),
                          fit: BoxFit.contain,
                        ),
                      )
                    : Icon(
                        Icons.image_outlined,
                        color: GlassLiquidTheme.textTertiary,
                        size: 44,
                      ),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: () async {
                  final r = await FilePicker.platform.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: ['png', 'jpg', 'jpeg'],
                  );
                  final path = r?.files.single.path;
                  if (path == null) return;
                  final saved = await PosConfig.instance.importLogo(path);
                  setState(() => _p.logoPath = saved);
                },
                icon: const Icon(Icons.upload),
                label: Text(
                  _p.logoPath.isEmpty ? 'Upload logo' : 'Replace logo',
                ),
              ),
            ],
          ),
        );
      case 3:
        return _shell(
          'Login image',
          'Displayed on the left side of the sign-in screen. ${PosConfig.logoSpec}',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 200,
                height: 280,
                decoration: BoxDecoration(
                  color: Colors.white10,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: GlassLiquidTheme.borderSubtle),
                ),
                child: _p.loginImagePath.isNotEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(10),
                        child: Image.file(
                          File(_p.loginImagePath),
                          fit: BoxFit.cover,
                        ),
                      )
                    : Icon(
                        Icons.image_outlined,
                        color: GlassLiquidTheme.textTertiary,
                        size: 44,
                      ),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: () async {
                  final r = await FilePicker.platform.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: ['png', 'jpg', 'jpeg'],
                  );
                  final path = r?.files.single.path;
                  if (path == null) return;
                  if (!mounted) return;
                  final saved = await PosConfig.instance.importLoginImage(path);
                  setState(() => _p.loginImagePath = saved);
                },
                icon: const Icon(Icons.upload),
                label: Text(
                  _p.loginImagePath.isEmpty ? 'Upload image' : 'Replace image',
                ),
              ),
            ],
          ),
        );
      case 4:
        return _shell(
          'How will you run the system?',
          'Offline keeps data on this computer; online gives your company '
              'its own private cloud database.',
          Column(
            children: [
              for (final (m, t, b) in [
                (
                  OperationMode.offlineOnly,
                  'Offline only',
                  'Everything stays on this computer.',
                ),
                (
                  OperationMode.onlineOnly,
                  'Online only',
                  'Your own private cloud database. Needs internet.',
                ),
                (
                  OperationMode.both,
                  'Offline + Online (recommended)',
                  'Works offline, syncs to your cloud database.',
                ),
              ])
                _radio(m, _p.mode, t, b, (v) => setState(() => _p.mode = v)),
            ],
          ),
        );
      case 5:
        return _shell(
          'Barcode devices',
          'These answers switch labelling and selling between scanner mode '
              'and manual mode.',
          Column(
            children: [
              SwitchListTile(
                value: _p.barcodeLabelPrinter,
                title: Text(
                  'I have a barcode label printer',
                  style: TextStyle(color: GlassLiquidTheme.textPrimary),
                ),
                subtitle: Text(
                  'Enables "Print label" on every product in Inventory.',
                  style: TextStyle(color: GlassLiquidTheme.textTertiary),
                ),
                onChanged: (v) => setState(() => _p.barcodeLabelPrinter = v),
              ),
              SwitchListTile(
                value: _p.barcodeScanner,
                title: Text(
                  'I have a barcode scanner',
                  style: TextStyle(color: GlassLiquidTheme.textPrimary),
                ),
                subtitle: Text(
                  'Scan items straight into the checkout; otherwise staff '
                  'search products manually.',
                  style: TextStyle(color: GlassLiquidTheme.textTertiary),
                ),
                onChanged: (v) => setState(() => _p.barcodeScanner = v),
              ),
            ],
          ),
        );
      case 6:
        return _shell(
          'Receipt',
          'The POS prints a simple, real receipt — not an invoice.',
          Column(
            children: [
              TextFormField(
                initialValue: _p.receiptFooter,
                decoration: _dec('Receipt footer message'),
                onChanged: (v) => _p.receiptFooter = v.trim(),
              ),
              const SizedBox(height: 14),
              TextFormField(
                initialValue: _p.currency,
                decoration: _dec('Currency', hint: 'UGX'),
                onChanged: (v) =>
                    _p.currency = v.trim().isEmpty ? 'UGX' : v.trim(),
              ),
            ],
          ),
        );
      case 7:
        return _shell(
          'VAT & tax',
          'Switch this on only if you are VAT-registered. Left off, no tax '
              'line ever appears on a receipt.',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                value: _p.taxEnabled,
                title: Text(
                  'I charge VAT',
                  style: TextStyle(color: GlassLiquidTheme.textPrimary),
                ),
                subtitle: Text(
                  'Receipts will show the VAT included in the total.',
                  style: TextStyle(color: GlassLiquidTheme.textTertiary),
                ),
                onChanged: (v) => setState(() => _p.taxEnabled = v),
              ),
              if (_p.taxEnabled) ...[
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: _p.tin,
                  decoration: _dec(
                    'TIN — Taxpayer Identification Number',
                    hint: 'e.g. 1000123456',
                  ),
                  onChanged: (v) => _p.tin = v.trim(),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: _p.trn,
                  decoration: _dec('TRN — Tax Registration Number (optional)'),
                  onChanged: (v) => _p.trn = v.trim(),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: _p.vatRate.toString(),
                  keyboardType: TextInputType.number,
                  decoration: _dec(
                    'VAT rate %',
                    hint: 'Uganda standard rate is 18',
                  ),
                  onChanged: (v) =>
                      _p.vatRate = double.tryParse(v.trim()) ?? 18.0,
                ),
              ],
            ],
          ),
        );
      case 8:
        return _shell(
          'Control center',
          'Which app(s) will the owner use to monitor the business?',
          Column(
            children: [
              for (final (c, t, b) in [
                (
                  ControlCenterChoice.phoneApp,
                  'Phone app',
                  'Monitor sales from your phone.',
                ),
                (
                  ControlCenterChoice.desktopApp,
                  'Desktop app',
                  'Control from a computer only.',
                ),
                (ControlCenterChoice.both, 'Both', 'Full flexibility.'),
              ])
                _radio(
                  c,
                  _p.controlCenter,
                  t,
                  b,
                  (v) => setState(() => _p.controlCenter = v),
                ),
            ],
          ),
        );
      case 9:
        return _shell(
          'Company website',
          'If yes, 7VoidLabs is notified to register your domain.',
          Column(
            children: [
              SwitchListTile(
                value: _p.websiteEnabled,
                title: Text(
                  'I want a website',
                  style: TextStyle(color: GlassLiquidTheme.textPrimary),
                ),
                onChanged: (v) => setState(() => _p.websiteEnabled = v),
              ),
              if (_p.websiteEnabled)
                TextFormField(
                  initialValue: _p.websiteDomain,
                  decoration: _dec(
                    'Desired domain name',
                    hint: 'e.g. myshop.co.ug',
                  ),
                  onChanged: (v) => _p.websiteDomain = v.trim(),
                ),
            ],
          ),
        );
      default:
        return _shell(
          'Review & finish',
          'Confirm and launch. Everything is editable later in Settings.',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _row('Company', _p.companyName),
              _row('Mode', _p.mode.name),
              _row('Barcode printer', _p.barcodeLabelPrinter ? 'Yes' : 'No'),
              _row('Barcode scanner', _p.barcodeScanner ? 'Yes' : 'No'),
              _row(
                'VAT',
                _p.taxEnabled
                    ? 'Charged at ${_p.vatRate}% · TIN ${_p.tin}'
                    : 'Not VAT-registered',
              ),
              _row('Control center', _p.controlCenter.name),
              _row(
                'Website',
                _p.websiteEnabled ? _p.websiteDomain : 'No website',
              ),
            ],
          ),
        );
    }
  }

  Widget _row(String k, String v) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        SizedBox(
          width: 150,
          child: Text(k, style: TextStyle(color: GlassLiquidTheme.textTertiary)),
        ),
        Expanded(
          child: Text(
            v.isEmpty ? '—' : v,
            style: TextStyle(color: GlassLiquidTheme.textPrimary),
          ),
        ),
      ],
    ),
  );

  Widget _radio<T>(
    T value,
    T group,
    String title,
    String body,
    void Function(T) onChanged,
  ) {
    final sel = value == group;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: sel
            ? GlassLiquidTheme.accentBlue.withOpacity(0.2)
            : Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: sel
              ? GlassLiquidTheme.accentBlue.withOpacity(0.5)
              : Colors.white.withOpacity(0.25),
        ),
      ),
      child: ListTile(
        onTap: () => onChanged(value),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: Icon(
          sel ? Icons.radio_button_checked : Icons.radio_button_off,
          color: sel ? GlassLiquidTheme.accentBlue : GlassLiquidTheme.textTertiary,
        ),
        title: Text(
          title,
          style: GoogleFonts.poppins(
            color: GlassLiquidTheme.textPrimary,
            fontWeight: FontWeight.w500,
          ),
        ),
        subtitle: Text(
          body,
          style: GoogleFonts.poppins(
            fontSize: 13,
            color: Colors.white.withOpacity(0.6),
          ),
        ),
      ),
    );
  }
}

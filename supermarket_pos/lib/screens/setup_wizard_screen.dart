import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../theme/glass_liquid_theme.dart';
import 'package:google_fonts/google_fonts.dart';

import '../config/pos_config.dart';
import 'login_screen.dart';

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
    'Branch',
    'Logo',
    'Login image',
    'Offline / Online',
    'Barcode devices',
    'Receipt',
    'VAT & tax',
    'Control center',
    'Website',
    'Optional modules',
    'Finish',
  ];

  final _branchKey = GlobalKey<FormState>();

  bool _validate() {
    switch (_step) {
      case 1:
        return _identityKey.currentState?.validate() ?? false;
      case 2:
        return _branchKey.currentState?.validate() ?? false;
      case 3:
        if (_p.logoPath.isEmpty) {
          _toast('Upload your company logo — it prints on every receipt.');
          return false;
        }
        return true;
      case 4:
        if (_p.loginImagePath.isEmpty) {
          _toast(
            'Upload a login image for the left side of the sign-in screen.',
          );
          return false;
        }
        return true;
      case 8:
        // A shop that says it charges VAT must say under which number.
        if (_p.taxEnabled && _p.tin.trim().isEmpty) {
          _toast('Enter your TIN — it must appear on a VAT receipt.');
          return false;
        }
        return true;
      case 10:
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
    // Mint a stable UUID branch id on first run; keep the human branch code.
    PosConfig.ensureBranchIdentity(_p, mintIdIfLegacyDefault: true);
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
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    'THEYE Setup',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 4, 20, 16),
                  child: Text(
                    'Supermarket POS',
                    style: TextStyle(color: Colors.white54, fontSize: 12),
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
                                      ? GlassLiquidTheme.accentGreen
                                      : Colors.white24),
                          ),
                          title: Text(
                            _steps[i],
                            style: TextStyle(
                              fontSize: 13,
                              color: i == _step ? Colors.white : Colors.white54,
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
                style: const TextStyle(
                  color: Colors.white,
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
          'Welcome to your Supermarket POS',
          'Powered by 7VoidLabs · software.7void.uk',
          const Text(
            'Answer a few questions so the POS carries your company name, '
            'logo and receipt details. Simple, fast, straight to the point — '
            'you can change everything later in Settings.\n\n'
            'The default manager login is  manager / manager  — change it '
            'immediately under Staff Shifts after first login.',
            style: TextStyle(color: Colors.white70, height: 1.5),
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
          'Branch',
          'This till belongs to one shop location. Branch code and id are '
              'the primary keys for future admin multi-branch control.',
          Form(
            key: _branchKey,
            child: Column(
              children: [
                TextFormField(
                  initialValue: _p.branchName,
                  decoration: _dec(
                    'Branch display name',
                    hint: 'e.g. Kampala Main Shop',
                  ),
                  validator: PosConfig.validateBranchName,
                  onChanged: (v) => _p.branchName = v.trim(),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: _p.branchCode,
                  decoration: _dec(
                    'Branch code (unique slug)',
                    hint: 'e.g. kampala — lowercase, no spaces',
                  ),
                  validator: PosConfig.validateBranchCode,
                  onChanged: (v) =>
                      _p.branchCode = PosConfig.normalizeBranchCode(v),
                ),
                const SizedBox(height: 12),
                Text(
                  'A stable branch id is created automatically when you '
                  'finish setup. Change display name freely later; treat '
                  'code/id as permanent keys.',
                  style: TextStyle(color: Colors.white54, fontSize: 12, height: 1.4),
                ),
              ],
            ),
          ),
        );
      case 3:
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
                  border: Border.all(color: Colors.white24),
                ),
                child: _p.logoPath.isNotEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(10),
                        child: Image.file(
                          File(_p.logoPath),
                          fit: BoxFit.contain,
                        ),
                      )
                    : const Icon(
                        Icons.image_outlined,
                        color: Colors.white38,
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
      case 4:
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
                  border: Border.all(color: Colors.white24),
                ),
                child: _p.loginImagePath.isNotEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(10),
                        child: Image.file(
                          File(_p.loginImagePath),
                          fit: BoxFit.cover,
                        ),
                      )
                    : const Icon(
                        Icons.image_outlined,
                        color: Colors.white38,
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
      case 5:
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
      case 6:
        return _shell(
          'Barcode devices',
          'These answers switch labelling and selling between scanner mode '
              'and manual mode.',
          Column(
            children: [
              SwitchListTile(
                value: _p.barcodeLabelPrinter,
                title: const Text(
                  'I have a barcode label printer',
                  style: TextStyle(color: Colors.white),
                ),
                subtitle: const Text(
                  'Enables "Print label" on every product in Inventory.',
                  style: TextStyle(color: Colors.white54),
                ),
                onChanged: (v) => setState(() => _p.barcodeLabelPrinter = v),
              ),
              SwitchListTile(
                value: _p.barcodeScanner,
                title: const Text(
                  'I have a barcode scanner',
                  style: TextStyle(color: Colors.white),
                ),
                subtitle: const Text(
                  'Scan items straight into the checkout; otherwise staff '
                  'search products manually.',
                  style: TextStyle(color: Colors.white54),
                ),
                onChanged: (v) => setState(() => _p.barcodeScanner = v),
              ),
            ],
          ),
        );
      case 7:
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
              const SizedBox(height: 14),
              TextFormField(
                initialValue: _p.defaultLowStockThreshold.toString(),
                keyboardType: TextInputType.number,
                decoration: _dec(
                  'Default low-stock threshold',
                  hint: 'e.g. 5',
                ),
                onChanged: (v) {
                  final n = int.tryParse(v.trim());
                  if (n != null && n >= 0) {
                    _p.defaultLowStockThreshold = n;
                  }
                },
              ),
            ],
          ),
        );
      case 8:
        return _shell(
          'VAT & tax',
          'Switch this on only if you are VAT-registered. Left off, no tax '
              'line ever appears on a receipt.',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                value: _p.taxEnabled,
                title: const Text(
                  'I charge VAT',
                  style: TextStyle(color: Colors.white),
                ),
                subtitle: const Text(
                  'Receipts will show the VAT included in the total.',
                  style: TextStyle(color: Colors.white54),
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
      case 9:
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
      case 10:
        return _shell(
          'Company website',
          'If yes, 7VoidLabs is notified to register your domain.',
          Column(
            children: [
              SwitchListTile(
                value: _p.websiteEnabled,
                title: const Text(
                  'I want a website',
                  style: TextStyle(color: Colors.white),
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
      case 11:
        return _shell(
          'Optional modules',
          'Turn these on only if the shop uses them. You can change this '
              'later in Settings → Installation / setup overrides.',
          Column(
            children: [
              SwitchListTile(
                value: _p.cashDrawerEnabled,
                activeThumbColor: GlassLiquidTheme.accentGreen,
                title: const Text(
                  'I use a cash drawer / float',
                  style: TextStyle(color: Colors.white),
                ),
                subtitle: const Text(
                  'Only needed when a cashier handles physical cash. '
                  'Turns the Cash Drawer sidebar section on or off.',
                  style: TextStyle(color: Colors.white54),
                ),
                onChanged: (v) => setState(() => _p.cashDrawerEnabled = v),
              ),
              SwitchListTile(
                value: _p.purchaseOrdersEnabled,
                activeThumbColor: GlassLiquidTheme.accentGreen,
                title: const Text(
                  'I raise purchase orders',
                  style: TextStyle(color: Colors.white),
                ),
                subtitle: const Text(
                  'Supplier reorder from low stock and receive deliveries.',
                  style: TextStyle(color: Colors.white54),
                ),
                onChanged: (v) =>
                    setState(() => _p.purchaseOrdersEnabled = v),
              ),
            ],
          ),
        );
      default:
        return _shell(
          'Review & finish',
          'Confirm and launch. Everything is editable later in Settings → '
              'Installation / setup overrides.',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _row('Company', _p.companyName),
              _row('Branch', '${_p.branchName} (${_p.branchCode})'),
              _row('Mode', _p.mode.name),
              _row('Currency', _p.currency),
              _row('Barcode printer', _p.barcodeLabelPrinter ? 'Yes' : 'No'),
              _row('Barcode scanner', _p.barcodeScanner ? 'Yes' : 'No'),
              _row('Cash drawer', _p.cashDrawerEnabled ? 'On' : 'Off'),
              _row(
                  'Purchase orders', _p.purchaseOrdersEnabled ? 'On' : 'Off'),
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
          child: Text(k, style: const TextStyle(color: Colors.white54)),
        ),
        Expanded(
          child: Text(
            v.isEmpty ? '—' : v,
            style: const TextStyle(color: Colors.white),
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
            ? Colors.white.withOpacity(0.14)
            : Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: sel
              ? Colors.white.withOpacity(0.4)
              : Colors.white.withOpacity(0.25),
        ),
      ),
      child: ListTile(
        onTap: () => onChanged(value),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: Icon(
          sel ? Icons.radio_button_checked : Icons.radio_button_off,
          color: sel ? Colors.white : Colors.white38,
        ),
        title: Text(
          title,
          style: GoogleFonts.poppins(
            color: Colors.white,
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

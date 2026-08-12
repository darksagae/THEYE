import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../theme/glass_liquid_theme.dart';
import 'package:google_fonts/google_fonts.dart';

import '../config/countries.dart';
import '../config/pos_config.dart';
import '../config/theye_storage.dart';
import '../models/models.dart';
import 'login_screen.dart';

/// First-run questionnaire — same shell as the Car Sales System wizard, but a
/// pharmacy POS prints receipts (not invoices) and carries the books, security
/// centre and tax registration blocks the owner asked for.
class SetupWizardScreen extends StatefulWidget {
  const SetupWizardScreen({super.key});

  @override
  State<SetupWizardScreen> createState() => _SetupWizardScreenState();
}

class _SetupWizardScreenState extends State<SetupWizardScreen> {
  final _p = PosConfig.instance.profile;
  int _step = 0;
  final _identityKey = GlobalKey<FormState>();
  final _contactKey = GlobalKey<FormState>();

  final _theyePassword = TextEditingController();
  final _theyePasswordConfirm = TextEditingController();

  static const _steps = [
    'Welcome',
    'Data folder',
    'Company',
    'Contact details',
    'Logo',
    'Login image',
    'Books & financial year',
    'Security centre',
    'Tax',
    'Offline / Online',
    'How you sell',
    'Devices & modules',
    'Receipt',
    'Control center',
    'Website',
    'Finish',
  ];

  static const _stepWelcome = 0;
  static const _stepDataFolder = 1;
  static const _stepCompany = 2;
  static const _stepContact = 3;
  static const _stepLogo = 4;
  static const _stepLoginImage = 5;
  static const _stepBooks = 6;
  static const _stepSecurity = 7;
  static const _stepTax = 8;
  static const _stepMode = 9;
  static const _stepSelling = 10;
  static const _stepBarcode = 11;
  static const _stepReceipt = 12;
  static const _stepControl = 13;
  static const _stepWebsite = 14;

  final String _dataFolder = TheyeStorage.defaultRootPath();

  @override
  void initState() {
    super.initState();
    // Uganda's financial year runs July–June; offer it rather than a blank.
    final now = DateTime.now();
    _p.financialYearGenesis ??=
        DateTime(now.month >= 7 ? now.year : now.year - 1, 7, 1);
    _p.booksYearGenesis ??= _p.financialYearGenesis;
    if (_p.currency.isEmpty || _p.country.isNotEmpty) {
      PosConfig.instance.applyCountry(_p.country);
    }
  }

  @override
  void dispose() {
    _theyePassword.dispose();
    _theyePasswordConfirm.dispose();
    super.dispose();
  }

  bool _validate() {
    switch (_step) {
      case _stepCompany:
        if (!(_identityKey.currentState?.validate() ?? false)) return false;
        if (_p.country.trim().isEmpty) {
          _toast('Select your country — the currency follows from it.');
          return false;
        }
        return true;
      case _stepContact:
        return _contactKey.currentState?.validate() ?? false;
      case _stepLogo:
        if (_p.logoPath.isEmpty) {
          _toast('Upload your company logo — it prints on every receipt.');
          return false;
        }
        return true;
      case _stepLoginImage:
        if (_p.loginImagePath.isEmpty) {
          _toast('Upload a login image for the left side of the sign-in screen.');
          return false;
        }
        return true;
      case _stepBooks:
        if (_p.financialYearGenesis == null || _p.booksYearGenesis == null) {
          _toast('Both the financial year and books year genesis are required.');
          return false;
        }
        if (_p.booksYearGenesis!.isBefore(_p.financialYearGenesis!)) {
          _toast('Books cannot begin before the financial year begins.');
          return false;
        }
        return true;
      case _stepSecurity:
        if (_theyePassword.text.isEmpty) {
          _toast('Set a Theye password — it guards your company settings.');
          return false;
        }
        if (_theyePassword.text.length < 4) {
          _toast('The Theye password must be at least 4 characters.');
          return false;
        }
        if (_theyePassword.text != _theyePasswordConfirm.text) {
          _toast('The two passwords do not match.');
          return false;
        }
        _p.setTheyePassword(_theyePassword.text);
        return true;
      case _stepTax:
        if (_p.taxEnabled && _p.tin.trim().isEmpty) {
          _toast('Enter your TIN, or switch tax off.');
          return false;
        }
        return true;
      case _stepWebsite:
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
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
      labelText: label, hintText: hint, border: const OutlineInputBorder());

  @override
  Widget build(BuildContext context) {
    final last = _step == _steps.length - 1;
    return Scaffold(
      backgroundColor: const Color(0xFF0E1116),
      body: Row(children: [
        Container(
          width: 220,
          color: const Color(0xFF141922),
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Text('THEYE Setup',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold)),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: Text('Pharmacy POS',
                  style: TextStyle(color: Colors.white54, fontSize: 12)),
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
                                : Colors.white24),
                      ),
                      title: Text(_steps[i],
                          style: TextStyle(
                              fontSize: 13,
                              color: i == _step
                                  ? Colors.white
                                  : Colors.white54)),
                    ),
                ],
              ),
            ),
          ]),
        ),
        Expanded(
          child: Column(children: [
            Expanded(child: _content()),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                      onPressed:
                          _step == 0 ? null : () => setState(() => _step--),
                      child: const Text('Back')),
                  ElevatedButton(
                      onPressed: last ? _finish : _next,
                      child: Text(last ? 'Finish & launch' : 'Continue')),
                ],
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _shell(String title, String subtitle, Widget child) =>
      SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            Text(subtitle,
                style: const TextStyle(color: Colors.white60, fontSize: 13)),
            const SizedBox(height: 24),
            child,
          ]),
        ),
      );

  Widget _content() {
    switch (_step) {
      case _stepWelcome:
        return _shell(
            'Welcome to your Pharmacy POS',
            'Powered by 7VoidLabs · software.7void.uk',
            const Text(
              'Answer a few questions so the system carries your company name, '
              'logo, books, tax details and receipt details. Simple, fast, '
              'straight to the point — you can change everything later in '
              'Settings.\n\n'
              'The default manager login is  manager / manager  — change it '
              'immediately under Settings → Staff & Shifts after first login.',
              style: TextStyle(color: Colors.white70, height: 1.5),
            ));

      case _stepDataFolder:
        return _shell(
            'Data folder',
            'Everything this pharmacy owns lives in one visible folder, so it '
                'is easy to back up.',
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white24),
                ),
                child: Row(children: [
                  const Icon(Icons.folder_open, color: Colors.lightBlueAccent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SelectableText(
                      _dataFolder,
                      style: GoogleFonts.robotoMono(
                          color: Colors.white, fontSize: 14),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              const Text(
                'On Windows this is C:\\Users\\Public\\Theye. It holds:\n\n'
                '   data\\        the pharmacy database\n'
                '   company\\     profile, logo, login image\n'
                '   catalogue\\   your imported drug list\n\n'
                'Back up this one folder and you have backed up the whole '
                'system.',
                style: TextStyle(color: Colors.white70, height: 1.6),
              ),
            ]));

      case _stepCompany:
        final selected = countryByName(_p.country);
        return _shell(
            'Company',
            'Shown on screens and printed on every receipt. The currency '
                'follows the country you select.',
            Form(
              key: _identityKey,
              child: Column(children: [
                TextFormField(
                  initialValue: _p.companyName,
                  decoration: _dec('Company name',
                      hint: 'e.g. Mulago Family Pharmacy'),
                  validator: PosConfig.validateCompanyName,
                  onChanged: (v) => _p.companyName = v.trim(),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: _p.addressLine,
                  decoration:
                      _dec('Address', hint: 'Plot, street or P.O. Box'),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Address is required' : null,
                  onChanged: (v) => _p.addressLine = v.trim(),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: selected?.name,
                  dropdownColor: const Color(0xFF141922),
                  decoration: _dec('Country'),
                  style: const TextStyle(color: Colors.white),
                  items: [
                    for (final c in kCountries)
                      DropdownMenuItem(
                          value: c.name,
                          child: Text('${c.name}  ·  ${c.currencyCode}')),
                  ],
                  onChanged: (v) => setState(
                      () => PosConfig.instance.applyCountry(v ?? 'Uganda')),
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: (selected?.cities ?? const [])
                              .contains(_p.city)
                          ? _p.city
                          : null,
                      dropdownColor: const Color(0xFF141922),
                      decoration: _dec('City'),
                      style: const TextStyle(color: Colors.white),
                      items: [
                        for (final city in selected?.cities ?? const <String>[])
                          DropdownMenuItem(value: city, child: Text(city)),
                      ],
                      onChanged: (v) => setState(() => _p.city = v ?? ''),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 180,
                    child: InputDecorator(
                      decoration: _dec('Currency (automatic)'),
                      child: Text(
                        '${_p.currency}   ${PosConfig.instance.currencySymbol}',
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ]),
              ]),
            ));

      case _stepContact:
        final dial = countryByName(_p.country)?.dialCode ?? '+256';
        return _shell(
            'Contact details',
            'Printed on receipts and used when 7VoidLabs needs to reach you.',
            Form(
              key: _contactKey,
              child: Column(children: [
                Row(children: [
                  Expanded(
                      child: TextFormField(
                    initialValue: _p.phone1,
                    decoration: _dec('Phone no.', hint: '$dial ...'),
                    validator: (v) => (v ?? '').trim().isEmpty
                        ? 'Phone number is required'
                        : null,
                    onChanged: (v) => _p.phone1 = v.trim(),
                  )),
                  const SizedBox(width: 12),
                  Expanded(
                      child: TextFormField(
                    initialValue: _p.phone2,
                    decoration: _dec('Mobile no.', hint: '$dial ...'),
                    onChanged: (v) => _p.phone2 = v.trim(),
                  )),
                ]),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: _p.taxNo,
                  decoration: _dec('Tax no.',
                      hint: 'As issued by the revenue authority'),
                  onChanged: (v) => _p.taxNo = v.trim(),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: _p.email,
                  decoration: _dec('E-mail'),
                  validator: (v) {
                    final t = (v ?? '').trim();
                    if (t.isEmpty) return null;
                    return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)
                        ? null
                        : 'Enter a valid e-mail address';
                  },
                  onChanged: (v) => _p.email = v.trim(),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: _p.websiteDomain,
                  decoration: _dec('Website',
                      hint: 'Leave blank if you do not have one yet'),
                  onChanged: (v) => _p.websiteDomain = v.trim(),
                ),
              ]),
            ));

      case _stepLogo:
        return _shell(
            'Company logo',
            'Printed at the top of every receipt. ${PosConfig.logoSpec}',
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
                        child: Image.file(File(_p.logoPath),
                            fit: BoxFit.contain))
                    : const Icon(Icons.image_outlined,
                        color: Colors.white38, size: 44),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: () async {
                  final r = await FilePicker.platform.pickFiles(
                      type: FileType.custom,
                      allowedExtensions: ['png', 'jpg', 'jpeg']);
                  final path = r?.files.single.path;
                  if (path == null) return;
                  final saved = await PosConfig.instance.importLogo(path);
                  setState(() => _p.logoPath = saved);
                },
                icon: const Icon(Icons.upload),
                label:
                    Text(_p.logoPath.isEmpty ? 'Upload logo' : 'Replace logo'),
              ),
            ]));

      case _stepLoginImage:
        return _shell(
            'Login image',
            'Displayed on the left side of the sign-in screen. ${PosConfig.logoSpec}',
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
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
                        child: Image.file(File(_p.loginImagePath),
                            fit: BoxFit.cover))
                    : const Icon(Icons.image_outlined,
                        color: Colors.white38, size: 44),
              ),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                onPressed: () async {
                  final r = await FilePicker.platform.pickFiles(
                      type: FileType.custom,
                      allowedExtensions: ['png', 'jpg', 'jpeg']);
                  final path = r?.files.single.path;
                  if (path == null) return;
                  if (!mounted) return;
                  final saved = await PosConfig.instance.importLoginImage(path);
                  setState(() => _p.loginImagePath = saved);
                },
                icon: const Icon(Icons.upload),
                label: Text(
                    _p.loginImagePath.isEmpty ? 'Upload image' : 'Replace image'),
              ),
            ]));

      case _stepBooks:
        return _shell(
            'Books & financial year',
            'When your accounting year starts, and the date this system starts '
                'keeping your books.',
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _dateTile(
                'Financial year genesis',
                'The first day of your accounting year — in Uganda usually '
                    '1 July.',
                _p.financialYearGenesis,
                (d) => setState(() => _p.financialYearGenesis = d),
              ),
              _dateTile(
                'Books year genesis',
                'The day this system begins recording. Same as the financial '
                    'year unless you are switching over mid-year.',
                _p.booksYearGenesis,
                (d) => setState(() => _p.booksYearGenesis = d),
              ),
            ]));

      case _stepSecurity:
        return _shell(
            'Security centre',
            'The Theye password protects your company settings, books and tax '
                'details from being changed by staff.',
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextFormField(
                controller: _theyePassword,
                obscureText: true,
                decoration: _dec('Theye password'),
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _theyePasswordConfirm,
                obscureText: true,
                decoration: _dec('Confirm Theye password'),
                style: const TextStyle(color: Colors.white),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: GlassLiquidTheme.accentOrange.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: GlassLiquidTheme.accentOrange.withOpacity(0.4)),
                ),
                child: const Row(children: [
                  Icon(Icons.shield_outlined, color: Colors.orangeAccent),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Keep this password safe. If you forget it, nobody in '
                      'your company can reset it — you must contact 7VoidLabs '
                      '(portal.7void.uk · support@7void.uk) and prove '
                      'ownership of this installation.',
                      style: TextStyle(color: Colors.white70, height: 1.5),
                    ),
                  ),
                ]),
              ),
            ]));

      case _stepTax:
        return _shell(
            'Tax',
            'Switch this on only if you are registered. It controls whether a '
                'tax line prints on receipts.',
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SwitchListTile(
                value: _p.taxEnabled,
                title: const Text('Enable tax',
                    style: TextStyle(color: Colors.white)),
                subtitle: const Text(
                    'Prints your TIN/TRN and a tax line on every receipt.',
                    style: TextStyle(color: Colors.white54)),
                onChanged: (v) => setState(() => _p.taxEnabled = v),
              ),
              if (_p.taxEnabled) ...[
                const SizedBox(height: 8),
                TextFormField(
                  initialValue: _p.tin,
                  decoration: _dec('TIN', hint: 'Taxpayer Identification No.'),
                  onChanged: (v) => _p.tin = v.trim(),
                ),
                const SizedBox(height: 14),
                TextFormField(
                  initialValue: _p.trn,
                  decoration: _dec('TRN', hint: 'Tax Registration No.'),
                  onChanged: (v) => _p.trn = v.trim(),
                ),
                const SizedBox(height: 14),
                _dateTile(
                  'Registration date',
                  'The date you were registered for tax.',
                  _p.taxRegistrationDate,
                  (d) => setState(() => _p.taxRegistrationDate = d),
                ),
                const SizedBox(height: 6),
                const Text('Period',
                    style: TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 8),
                for (final (period, title, body) in [
                  (TaxPeriod.yearly, 'Yearly (default)',
                      'One return per financial year.'),
                  (TaxPeriod.monthly, 'Monthly',
                      'A return every month.'),
                ])
                  _radio(period, _p.taxPeriod, title, body,
                      (v) => setState(() => _p.taxPeriod = v)),
              ],
            ]));

      case _stepMode:
        return _shell(
            'How will you run the system?',
            'Offline keeps data on this computer; online gives your company '
                'its own private cloud database.',
            Column(children: [
              for (final (m, t, b) in [
                (OperationMode.offlineOnly, 'Offline only',
                    'Everything stays on this computer.'),
                (OperationMode.onlineOnly, 'Online only',
                    'Your own private cloud database. Needs internet.'),
                (OperationMode.both, 'Offline + Online (recommended)',
                    'Works offline, syncs to your cloud database.'),
              ])
                _radio(m, _p.mode, t, b, (v) => setState(() => _p.mode = v)),
            ]));

      case _stepSelling:
        return _shell(
            'How do you sell?',
            'This chooses which prices inventory collects and whether the till '
                'sells by unit, by pack, or both.',
            Column(children: [
              for (final (m, t, b) in [
                (
                  SellingMode.retail,
                  'Retail',
                  'Sell by unit (tablet, bottle). Unit cost and unit sale price.'
                ),
                (
                  SellingMode.wholesale,
                  'Wholesale',
                  'Sell by pack. Pack cost, pack sale, and qty per pack.'
                ),
                (
                  SellingMode.both,
                  'Retail + Wholesale',
                  'Collect both unit and pack prices; cashier picks at the till.'
                ),
              ])
                _radio(m, _p.sellingMode, t, b,
                    (v) => setState(() => _p.sellingMode = v)),
            ]));

      case _stepBarcode:
        return _shell(
            'Devices & modules',
            'Barcode hardware and optional till modules. Turn off anything '
                'this pharmacy does not use.',
            Column(children: [
              SwitchListTile(
                value: _p.barcodeLabelPrinter,
                title: const Text('I have a barcode label printer',
                    style: TextStyle(color: Colors.white)),
                subtitle: const Text(
                    'Enables "Print label" on every product in Inventory '
                    'Vouchers.',
                    style: TextStyle(color: Colors.white54)),
                onChanged: (v) => setState(() => _p.barcodeLabelPrinter = v),
              ),
              SwitchListTile(
                value: _p.barcodeScanner,
                title: const Text('I have a barcode scanner',
                    style: TextStyle(color: Colors.white)),
                subtitle: const Text(
                    'Scan items straight into the checkout; otherwise staff '
                    'search medicines manually.',
                    style: TextStyle(color: Colors.white54)),
                onChanged: (v) => setState(() => _p.barcodeScanner = v),
              ),
              SwitchListTile(
                value: _p.cashDrawerEnabled,
                activeThumbColor: GlassLiquidTheme.accentGreen,
                title: const Text('I use a cash drawer / float',
                    style: TextStyle(color: Colors.white)),
                subtitle: const Text(
                    'Only needed when a cashier handles physical cash. '
                    'Turns the Cash Drawer sidebar section on or off.',
                    style: TextStyle(color: Colors.white54)),
                onChanged: (v) => setState(() => _p.cashDrawerEnabled = v),
              ),
              SwitchListTile(
                value: _p.purchaseOrdersEnabled,
                activeThumbColor: GlassLiquidTheme.accentGreen,
                title: const Text('I use purchase orders',
                    style: TextStyle(color: Colors.white)),
                subtitle: const Text(
                    'Supplier reorder and delivery receiving. Turn off if '
                    'you only restock through Inventory Vouchers.',
                    style: TextStyle(color: Colors.white54)),
                onChanged: (v) =>
                    setState(() => _p.purchaseOrdersEnabled = v),
              ),
            ]));

      case _stepReceipt:
        return _shell(
            'Receipt',
            'The POS prints a simple, real receipt — every one carries its own '
                'receipt number.',
            Column(children: [
              TextFormField(
                initialValue: _p.receiptFooter,
                decoration: _dec('Receipt footer message'),
                onChanged: (v) => _p.receiptFooter = v.trim(),
              ),
              const SizedBox(height: 14),
              InputDecorator(
                decoration: _dec('Currency (from your country)'),
                child: Text(_p.currency,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ]));

      case _stepControl:
        return _shell(
            'Control center',
            'Which app(s) will the owner use to monitor the business?',
            Column(children: [
              for (final (c, t, b) in [
                (ControlCenterChoice.phoneApp, 'Phone app',
                    'Monitor sales from your phone.'),
                (ControlCenterChoice.desktopApp, 'Desktop app',
                    'Control from a computer only.'),
                (ControlCenterChoice.both, 'Both', 'Full flexibility.'),
              ])
                _radio(c, _p.controlCenter, t, b,
                    (v) => setState(() => _p.controlCenter = v)),
            ]));

      case _stepWebsite:
        return _shell(
            'Company website',
            'If yes, 7VoidLabs is notified to register your domain.',
            Column(children: [
              SwitchListTile(
                value: _p.websiteEnabled,
                title: const Text('I want a website',
                    style: TextStyle(color: Colors.white)),
                onChanged: (v) => setState(() => _p.websiteEnabled = v),
              ),
              if (_p.websiteEnabled)
                TextFormField(
                  initialValue: _p.websiteDomain,
                  decoration:
                      _dec('Desired domain name', hint: 'e.g. myshop.co.ug'),
                  onChanged: (v) => _p.websiteDomain = v.trim(),
                ),
            ]));

      default:
        final df = DateFormat('dd MMM yyyy');
        return _shell(
            'Review & finish',
            'Confirm and launch. Everything is editable later in Settings.',
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _row('Company', _p.companyName),
              _row('Address',
                  [_p.addressLine, _p.city, _p.country].where((s) => s.isNotEmpty).join(', ')),
              _row('Currency', _p.currency),
              _row('Phone / mobile',
                  [_p.phone1, _p.phone2].where((s) => s.isNotEmpty).join(' · ')),
              _row('E-mail', _p.email),
              _row('Financial year from',
                  _p.financialYearGenesis == null ? '' : df.format(_p.financialYearGenesis!)),
              _row('Books from',
                  _p.booksYearGenesis == null ? '' : df.format(_p.booksYearGenesis!)),
              _row('Theye password', _p.hasTheyePassword ? 'Set' : 'Not set'),
              _row('Tax',
                  _p.taxEnabled ? 'On · TIN ${_p.tin} · ${_p.taxPeriod.name}' : 'Off'),
              _row('Mode', _p.mode.name),
              _row('Selling', _p.sellingMode.label),
              _row('Barcode printer', _p.barcodeLabelPrinter ? 'Yes' : 'No'),
              _row('Barcode scanner', _p.barcodeScanner ? 'Yes' : 'No'),
              _row('Cash drawer', _p.cashDrawerEnabled ? 'On' : 'Off'),
              _row('Purchase orders', _p.purchaseOrdersEnabled ? 'On' : 'Off'),
              _row('Control center', _p.controlCenter.name),
              _row('Website',
                  _p.websiteEnabled ? _p.websiteDomain : 'No website'),
              _row('Data folder', _dataFolder),
            ]));
    }
  }

  Widget _dateTile(String label, String body, DateTime? value,
      void Function(DateTime) onPicked) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.25)),
      ),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: const Icon(Icons.event, color: Colors.lightBlueAccent),
        title: Text(label,
            style: GoogleFonts.poppins(
                color: Colors.white, fontWeight: FontWeight.w500)),
        subtitle: Text(body,
            style: GoogleFonts.poppins(
                fontSize: 13, color: Colors.white.withOpacity(0.6))),
        trailing: Text(
          value == null ? 'Select' : DateFormat('dd MMM yyyy').format(value),
          style: GoogleFonts.poppins(
              color: Colors.white, fontWeight: FontWeight.w600),
        ),
        onTap: () async {
          final picked = await showDatePicker(
            context: context,
            firstDate: DateTime(1990),
            lastDate: DateTime(DateTime.now().year + 5),
            initialDate: value ?? DateTime.now(),
          );
          if (picked != null) onPicked(picked);
        },
      ),
    );
  }

  Widget _row(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          SizedBox(
              width: 150,
              child: Text(k, style: const TextStyle(color: Colors.white54))),
          Expanded(
              child: Text(v.isEmpty ? '—' : v,
                  style: const TextStyle(color: Colors.white))),
        ]),
      );

  Widget _radio<T>(T value, T group, String title, String body,
      void Function(T) onChanged) {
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
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: Icon(
            sel ? Icons.radio_button_checked : Icons.radio_button_off,
            color: sel ? GlassLiquidTheme.accentBlue : Colors.white38),
        title: Text(title,
            style: GoogleFonts.poppins(
                color: Colors.white, fontWeight: FontWeight.w500)),
        subtitle: Text(body,
            style: GoogleFonts.poppins(
                fontSize: 13, color: Colors.white.withOpacity(0.6))),
      ),
    );
  }
}

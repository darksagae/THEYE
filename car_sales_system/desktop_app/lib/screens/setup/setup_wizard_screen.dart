import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:theye_ui/theme.dart';

import '../../services/company/branding_push_service.dart';
import '../../services/company/company_config.dart';
import '../../services/company/developer_contact.dart';
import '../root_gate.dart';

/// First-run questionnaire that brands and configures the system for the
/// buying company. Until it is completed the rest of the app is locked.
class SetupWizardScreen extends StatefulWidget {
  const SetupWizardScreen({super.key});

  @override
  State<SetupWizardScreen> createState() => _SetupWizardScreenState();
}

class _SetupWizardScreenState extends State<SetupWizardScreen> {
  final _profile = CompanyConfig.instance.profile;
  final _pageController = PageController();
  int _step = 0;

  final _identityKey = GlobalKey<FormState>();
  final _bankKey = GlobalKey<FormState>();

  static const _steps = [
    'Welcome',
    'Company identity',
    'Logo',
    'Offline / Online',
    'Invoice format',
    'Bank information',
    'Address & socials',
    'Signature block',
    'Control center',
    'Website',
    'Finish',
  ];

  bool _validateCurrent() {
    switch (_step) {
      case 1:
        return _identityKey.currentState?.validate() ?? false;
      case 2:
        if (_profile.logoPath.isEmpty) {
          _toast('Please upload your company logo — it replaces the old logo '
              'everywhere, including the invoice watermark.');
          return false;
        }
        return true;
      case 5:
        return _bankKey.currentState?.validate() ?? false;
      case 9:
        if (_profile.websiteEnabled && _profile.websiteDomain.trim().isEmpty) {
          _toast('Enter the domain name you want, or answer No.');
          return false;
        }
        return true;
      default:
        return true;
    }
  }

  /// Index of the control-centre step, which only applies to companies that
  /// chose an online mode.
  static const int _controlCentreStep = 8;

  /// A company running offline-only has no control centre: it exists to watch
  /// the system remotely, which needs the cloud. Skip the question entirely
  /// rather than collecting an answer that will never be honoured.
  bool _stepApplies(int step) =>
      step != _controlCentreStep || _profile.mode != OperationMode.offlineOnly;

  int _stepAfter(int from) {
    var next = from + 1;
    while (next < _steps.length - 1 && !_stepApplies(next)) {
      next++;
    }
    return next;
  }

  int _stepBefore(int from) {
    var prev = from - 1;
    while (prev > 0 && !_stepApplies(prev)) {
      prev--;
    }
    return prev;
  }

  Future<void> _goTo(int step) async {
    setState(() => _step = step);
    _pageController.animateToPage(step,
        duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    await CompanyConfig.instance.save(); // survive interruption mid-setup
  }

  Future<void> _next() async {
    if (!_validateCurrent()) return;
    if (_step == 9 && _profile.websiteEnabled) {
      // Fire the developer notification for domain registration.
      DeveloperContact.instance
          .requestDomainRegistration(_profile.websiteDomain.trim());
    }
    if (_step < _steps.length - 1) {
      await _goTo(_stepAfter(_step));
    }
  }

  void _back() {
    if (_step > 0) {
      final prev = _stepBefore(_step);
      setState(() => _step = prev);
      _pageController.animateToPage(prev,
          duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  Future<void> _finish() async {
    _profile.setupComplete = true;
    await CompanyConfig.instance.save();
    // Hand the fresh branding to the control app if it is already reachable;
    // otherwise pairing and the next launch will deliver it.
    unawaited(BrandingPushService.instance.push());
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const RootGate()));
  }

  void _toast(String msg) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(msg)));

  /// Picks an image and hands it to [apply], which is responsible for copying
  /// it into the profile and repointing [CompanyProfile] atomically.
  Future<void> _pickImage(Future<void> Function(String path) apply) async {
    final res = await FilePicker.platform.pickFiles(
        type: FileType.custom, allowedExtensions: ['png', 'jpg', 'jpeg']);
    final path = res?.files.single.path;
    if (path == null) return;
    await apply(path);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0E1116),
      body: Row(
        children: [
          _buildSidebar(),
          Expanded(
            child: Column(
              children: [
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      _welcomeStep(),
                      _identityStep(),
                      _logoStep(),
                      _modeStep(),
                      _invoiceFormatStep(),
                      _bankStep(),
                      _socialsStep(),
                      _signatureStep(),
                      _controlCenterStep(),
                      _websiteStep(),
                      _finishStep(),
                    ],
                  ),
                ),
                _buildNavBar(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar() {
    return Container(
      width: 230,
      color: const Color(0xFF141922),
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Text('THEYE Setup',
                style: TextStyle(
                    color: GlassLiquidTheme.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.bold)),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Text('Car Sales System',
                style: TextStyle(color: Colors.white54, fontSize: 12)),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _steps.length,
              itemBuilder: (_, i) {
                final skipped = !_stepApplies(i);
                final done = i < _step && !skipped;
                final active = i == _step;
                return ListTile(
                  dense: true,
                  leading: Icon(
                    skipped
                        ? Icons.remove_circle_outline
                        : done
                            ? Icons.check_circle
                            : (active
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off),
                    size: 18,
                    color: skipped
                        ? Colors.white12
                        : done
                            ? Colors.greenAccent
                            : (active
                                ? Colors.lightBlueAccent
                                : Colors.white24),
                  ),
                  title: Text(
                    skipped ? '${_steps[i]} — not needed offline' : _steps[i],
                    style: TextStyle(
                      fontSize: 13,
                      color: skipped
                          ? Colors.white24
                          : (active ? GlassLiquidTheme.textPrimary : Colors.white54),
                      fontStyle: skipped ? FontStyle.italic : FontStyle.normal,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavBar() {
    final last = _step == _steps.length - 1;
    return Container(
      padding: const EdgeInsets.all(16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton(
            onPressed: _step == 0 ? null : _back,
            child: const Text('Back'),
          ),
          ElevatedButton(
            onPressed: last ? _finish : _next,
            child: Text(last ? 'Finish & launch' : 'Continue'),
          ),
        ],
      ),
    );
  }

  Widget _stepShell({required String title, String? subtitle, required Widget child}) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: TextStyle(
                    color: GlassLiquidTheme.textPrimary,
                    fontSize: 24,
                    fontWeight: FontWeight.bold)),
            if (subtitle != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(subtitle,
                    style:
                        TextStyle(color: GlassLiquidTheme.textSecondary, fontSize: 13)),
              ),
            const SizedBox(height: 24),
            child,
          ],
        ),
      ),
    );
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
      labelText: label, hintText: hint, border: const OutlineInputBorder());

  // ---------- Steps ----------

  Widget _welcomeStep() => _stepShell(
        title: 'Welcome to your Car Sales System',
        subtitle: 'Powered by 7VoidLabs · theye.7void.uk',
        child: Text(
          'Before you start, answer a few questions so the system carries your '
          'company\'s name, logo, invoice design, bank details and contacts.\n\n'
          'Everything you enter here appears on your invoices, quotations, '
          'demand letters, e-mails and WhatsApp messages — so fill it '
          'carefully. You can change any answer later in Settings.',
          style: TextStyle(color: GlassLiquidTheme.textSecondary, height: 1.5),
        ),
      );

  Widget _identityStep() => _stepShell(
        title: 'Company identity',
        subtitle:
            'The company name replaces the previous branding everywhere in the system.',
        child: Form(
          key: _identityKey,
          child: Column(children: [
            TextFormField(
              initialValue: _profile.companyName,
              decoration: _dec('Company name',
                  hint: 'e.g. Sunrise Motors Uganda Ltd (max 10 words)'),
              validator: CompanyConfig.validateCompanyName,
              onChanged: (v) => _profile.companyName = v.trim(),
            ),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: _profile.tagline,
              decoration: _dec('Tagline (optional)',
                  hint: 'Short slogan shown under your name'),
              onChanged: (v) => _profile.tagline = v.trim(),
            ),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: TextFormField(
                  initialValue: _profile.phone1,
                  decoration: _dec('Phone 1', hint: '+256 ...'),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty ? 'Phone 1 is required' : null,
                  onChanged: (v) => _profile.phone1 = v.trim(),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  initialValue: _profile.phone2,
                  decoration: _dec('Phone 2 (optional)'),
                  onChanged: (v) => _profile.phone2 = v.trim(),
                ),
              ),
            ]),
            const SizedBox(height: 16),
            TextFormField(
              initialValue: _profile.email,
              decoration: _dec('Company e-mail'),
              validator: (v) => (v ?? '').contains('@') ? null : 'Enter a valid e-mail',
              onChanged: (v) => _profile.email = v.trim(),
            ),
          ]),
        ),
      );

  Widget _logoStep() => _stepShell(
        title: 'Company logo',
        subtitle: 'Used on every screen, invoice header AND the invoice '
            'watermark. ${CompanyConfig.logoSpec}',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 180,
              height: 180,
              decoration: BoxDecoration(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white24),
              ),
              child: _profile.logoPath.isNotEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(12),
                      child: Image.file(File(_profile.logoPath),
                          fit: BoxFit.contain),
                    )
                  : const Center(
                      child: Icon(Icons.image_outlined,
                          color: Colors.white38, size: 48)),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () =>
                  _pickImage(CompanyConfig.instance.setLogoImage),
              icon: const Icon(Icons.upload),
              label: Text(_profile.logoPath.isEmpty
                  ? 'Upload logo'
                  : 'Replace logo'),
            ),
          ],
        ),
      );

  Widget _modeStep() => _stepShell(
        title: 'How will you run the system?',
        subtitle:
            'This decides whether your data lives on this computer, in your own '
            'private cloud database, or both (recommended for multiple branches).',
        child: Column(
          children: [
            _radioCard<OperationMode>(
              value: OperationMode.offlineOnly,
              group: _profile.mode,
              title: 'Offline only',
              body: 'Everything stays on this computer. No internet needed.',
              onChanged: (v) => setState(() => _profile.mode = v),
            ),
            _radioCard<OperationMode>(
              value: OperationMode.onlineOnly,
              group: _profile.mode,
              title: 'Online only',
              body: 'Your own private cloud database (provisioned for your '
                  'company by 7VoidLabs). Requires internet.',
              onChanged: (v) => setState(() => _profile.mode = v),
            ),
            _radioCard<OperationMode>(
              value: OperationMode.both,
              group: _profile.mode,
              title: 'Offline + Online (recommended)',
              body: 'Works offline and syncs to your private cloud database '
                  'when internet is available — sometimes called "hybrid".',
              onChanged: (v) => setState(() => _profile.mode = v),
            ),
          ],
        ),
      );

  Widget _invoiceFormatStep() {
    final formats = [
      (InvoiceFormatId.classic, 'Classic (default)',
          'The proven original layout — full detail, bank footer, watermark.'),
      (InvoiceFormatId.modern, 'Modern',
          'Bold colored header band, clean tables, logo watermark.'),
      (InvoiceFormatId.minimal, 'Minimal',
          'Black & white, maximum whitespace, small footprint.'),
      (InvoiceFormatId.elegant, 'Elegant',
          'Serif accents, framed totals, centered watermark.'),
    ];
    return _stepShell(
      title: 'Choose your invoice format',
      subtitle:
          'Your logo and bank details are applied to whichever format you pick — '
          'including the watermark.',
      child: Column(
        children: [
          for (final f in formats)
            _radioCard<InvoiceFormatId>(
              value: f.$1,
              group: _profile.invoiceFormat,
              title: f.$2,
              body: f.$3,
              onChanged: (v) => setState(() => _profile.invoiceFormat = v),
            ),
          const SizedBox(height: 16),
          TextFormField(
            initialValue: _profile.ttChargeUsd.toStringAsFixed(2),
            decoration: _dec('Default TT charge (USD)').copyWith(
              helperText:
                  'Telegraphic transfer fee added to every Phase 1 invoice. '
                  'Staff can still override it per invoice. Enter 0 if you '
                  'do not charge one.',
              helperMaxLines: 3,
            ),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            validator: (v) {
              final parsed = double.tryParse((v ?? '').trim());
              if (parsed == null) return 'Enter an amount, e.g. 40.00';
              if (parsed < 0) return 'TT charge cannot be negative';
              return null;
            },
            onChanged: (v) {
              final parsed = double.tryParse(v.trim());
              if (parsed != null && parsed >= 0) _profile.ttChargeUsd = parsed;
            },
          ),
          const SizedBox(height: 8),
          Card(
            color: const Color(0xFF1B2230),
            child: ListTile(
              leading:
                  const Icon(Icons.design_services, color: Colors.amberAccent),
              title: Text('Want something unique? — 7VoidLabs',
                  style: TextStyle(color: GlassLiquidTheme.textPrimary)),
              subtitle: Text(
                  'Tap to contact the developer and get a custom invoice '
                  'format designed for your company.',
                  style: TextStyle(color: GlassLiquidTheme.textSecondary)),
              onTap: () async {
                final ok = await DeveloperContact.instance
                    .requestCustomInvoiceFormat();
                _toast(ok
                    ? 'Request sent to 7VoidLabs — they will contact you.'
                    : 'Could not reach 7VoidLabs right now. Try again later.');
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _bankStep() => _stepShell(
        title: 'Bank information',
        subtitle:
            'Shown on your invoices in exactly this order. Leave blank any line '
            'you don\'t want printed.',
        child: Form(
          key: _bankKey,
          child: Column(children: [
            _bankField('Payee (account name)', (b, v) => b.payee = v,
                _profile.bank.payee, required: true),
            _bankField('Bank name', (b, v) => b.bankName = v,
                _profile.bank.bankName, required: true),
            _bankField('Bank address', (b, v) => b.bankAddress = v,
                _profile.bank.bankAddress),
            Row(children: [
              Expanded(
                  child: _bankField('Bank code', (b, v) => b.bankCode = v,
                      _profile.bank.bankCode)),
              const SizedBox(width: 12),
              Expanded(
                  child: _bankField('Branch code', (b, v) => b.branchCode = v,
                      _profile.bank.branchCode)),
            ]),
            _bankField('SWIFT code', (b, v) => b.swiftCode = v,
                _profile.bank.swiftCode),
            _bankField('Account No (UGX)', (b, v) => b.accountNumberUgx = v,
                _profile.bank.accountNumberUgx, required: true),
            _bankField('Account No (USD)', (b, v) => b.accountNumberUsd = v,
                _profile.bank.accountNumberUsd),
            _bankField('Mobile money name', (b, v) => b.mobileMoneyName = v,
                _profile.bank.mobileMoneyName),
            _bankField('Mobile money number', (b, v) => b.mobileMoneyNumber = v,
                _profile.bank.mobileMoneyNumber),
          ]),
        ),
      );

  Widget _bankField(String label, void Function(BankInfo, String) set,
      String initial, {bool required = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        initialValue: initial,
        decoration: _dec(label),
        validator: required
            ? (v) => (v ?? '').trim().isEmpty ? '$label is required' : null
            : null,
        onChanged: (v) => set(_profile.bank, v.trim()),
      ),
    );
  }

  Widget _socialsStep() => _stepShell(
        title: 'Address & social media',
        subtitle: 'These appear on the invoice footer exactly as entered.',
        child: Column(children: [
          TextFormField(
            initialValue: _profile.addressLine,
            decoration:
                _dec('Address', hint: 'P.O. Box 000000, Kampala - Uganda'),
            onChanged: (v) => _profile.addressLine = v.trim(),
          ),
          const SizedBox(height: 14),
          TextFormField(
            initialValue: _profile.socials.handle,
            decoration: _dec('Social handle', hint: '@your_company'),
            onChanged: (v) => _profile.socials.handle = v.trim(),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
                child: TextFormField(
              initialValue: _profile.socials.facebook,
              decoration: _dec('Facebook'),
              onChanged: (v) => _profile.socials.facebook = v.trim(),
            )),
            const SizedBox(width: 12),
            Expanded(
                child: TextFormField(
              initialValue: _profile.socials.instagram,
              decoration: _dec('Instagram'),
              onChanged: (v) => _profile.socials.instagram = v.trim(),
            )),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
                child: TextFormField(
              initialValue: _profile.socials.tiktok,
              decoration: _dec('TikTok'),
              onChanged: (v) => _profile.socials.tiktok = v.trim(),
            )),
            const SizedBox(width: 12),
            Expanded(
                child: TextFormField(
              initialValue: _profile.socials.whatsapp,
              decoration: _dec('WhatsApp number'),
              onChanged: (v) => _profile.socials.whatsapp = v.trim(),
            )),
          ]),
        ]),
      );

  Widget _signatureStep() {
    final needsImage = _profile.signatureBlock != SignatureBlockType.qrCode;
    return _stepShell(
      title: 'Invoice signature block',
      subtitle:
          'Replaces the old "Business & Logistics Partner" line at the bottom '
          'of the invoice.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _radioCard<SignatureBlockType>(
            value: SignatureBlockType.signature,
            group: _profile.signatureBlock,
            title: 'Signature',
            body: 'Upload an image of the authorised signature.',
            onChanged: (v) => setState(() => _profile.signatureBlock = v),
          ),
          _radioCard<SignatureBlockType>(
            value: SignatureBlockType.qrCode,
            group: _profile.signatureBlock,
            title: 'QR code',
            body: 'A QR code with your company contacts is printed instead.',
            onChanged: (v) => setState(() => _profile.signatureBlock = v),
          ),
          _radioCard<SignatureBlockType>(
            value: SignatureBlockType.stamp,
            group: _profile.signatureBlock,
            title: 'Stamp',
            body: 'Upload an image of your company stamp.',
            onChanged: (v) => setState(() => _profile.signatureBlock = v),
          ),
          const SizedBox(height: 12),
          if (needsImage)
            Row(children: [
              if (_profile.signatureImagePath.isNotEmpty)
                Container(
                  width: 120,
                  height: 70,
                  margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(
                      color: GlassLiquidTheme.textPrimary,
                      borderRadius: BorderRadius.circular(6)),
                  child: Image.file(File(_profile.signatureImagePath),
                      fit: BoxFit.contain),
                ),
              ElevatedButton.icon(
                onPressed: () =>
                    _pickImage(CompanyConfig.instance.setSignatureImage),
                icon: const Icon(Icons.upload),
                label: Text(_profile.signatureBlock == SignatureBlockType.stamp
                    ? 'Upload stamp image'
                    : 'Upload signature image'),
              ),
            ])
          else
            TextFormField(
              initialValue: _profile.qrData,
              decoration: _dec('QR content (optional)',
                  hint: 'Leave empty to auto-fill with your contacts'),
              onChanged: (v) => _profile.qrData = v.trim(),
            ),
        ],
      ),
    );
  }

  Widget _controlCenterStep() => _stepShell(
        title: 'Control center',
        subtitle: 'Which app(s) will the owner use to monitor the business?',
        child: Column(children: [
          _radioCard<ControlCenterChoice>(
            value: ControlCenterChoice.phoneApp,
            group: _profile.controlCenter,
            title: 'Phone app',
            body: 'Monitor sales and control machines from your phone.',
            onChanged: (v) => setState(() => _profile.controlCenter = v),
          ),
          _radioCard<ControlCenterChoice>(
            value: ControlCenterChoice.desktopApp,
            group: _profile.controlCenter,
            title: 'Desktop app',
            body: 'Control from this or another computer only.',
            onChanged: (v) => setState(() => _profile.controlCenter = v),
          ),
          _radioCard<ControlCenterChoice>(
            value: ControlCenterChoice.both,
            group: _profile.controlCenter,
            title: 'Both phone and desktop',
            body: 'Full flexibility (requires online or offline+online mode).',
            onChanged: (v) => setState(() => _profile.controlCenter = v),
          ),
        ]),
      );

  Widget _websiteStep() => _stepShell(
        title: 'Company website',
        subtitle:
            'If yes, 7VoidLabs is notified to register your domain and connect '
            'the customer-facing website for your company.',
        child: Column(children: [
          SwitchListTile(
            value: _profile.websiteEnabled,
            title: Text('I want a website',
                style: TextStyle(color: GlassLiquidTheme.textPrimary)),
            onChanged: (v) => setState(() => _profile.websiteEnabled = v),
          ),
          if (_profile.websiteEnabled)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextFormField(
                initialValue: _profile.websiteDomain,
                decoration: _dec('Desired domain name',
                    hint: 'e.g. sunrisemotors.co.ug'),
                onChanged: (v) => _profile.websiteDomain = v.trim(),
              ),
            ),
        ]),
      );

  Widget _finishStep() {
    final p = _profile;
    String modeLabel(OperationMode m) => switch (m) {
          OperationMode.offlineOnly => 'Offline only',
          OperationMode.onlineOnly => 'Online only',
          OperationMode.both => 'Offline + Online',
        };
    return _stepShell(
      title: 'Review & finish',
      subtitle: 'Confirm everything below, then launch your system.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _reviewRow('Company', p.companyName),
          _reviewRow('Logo', p.logoPath.isEmpty ? '— missing —' : 'uploaded'),
          _reviewRow('Mode', modeLabel(p.mode)),
          _reviewRow('Invoice format', p.invoiceFormat.name),
          _reviewRow('Default TT charge',
              'USD ${p.ttChargeUsd.toStringAsFixed(2)}'),
          _reviewRow('Bank payee', p.bank.payee),
          _reviewRow('Address', p.addressLine),
          _reviewRow('Signature block', p.signatureBlock.name),
          _reviewRow(
              'Control center',
              p.mode == OperationMode.offlineOnly
                  ? 'None — offline only'
                  : p.controlCenter.name),
          _reviewRow('Website',
              p.websiteEnabled ? p.websiteDomain : 'No website'),
          const SizedBox(height: 16),
          const Text(
            'You can change any of these later under Settings → Company profile.',
            style: TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _reviewRow(String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          SizedBox(
              width: 140,
              child: Text(k, style: const TextStyle(color: Colors.white54))),
          Expanded(
              child: Text(v.isEmpty ? '—' : v,
                  style: TextStyle(color: GlassLiquidTheme.textPrimary))),
        ]),
      );

  Widget _radioCard<T>({
    required T value,
    required T group,
    required String title,
    required String body,
    required void Function(T) onChanged,
  }) {
    final selected = value == group;
    return Card(
      color: selected ? const Color(0xFF1E3A5F) : const Color(0xFF161C26),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
            color: selected ? Colors.lightBlueAccent : Colors.white12),
      ),
      child: ListTile(
        onTap: () => onChanged(value),
        leading: Icon(
            selected ? Icons.radio_button_checked : Icons.radio_button_off,
            color: selected ? Colors.lightBlueAccent : Colors.white38),
        title: Text(title, style: TextStyle(color: GlassLiquidTheme.textPrimary)),
        subtitle: Text(body, style: TextStyle(color: GlassLiquidTheme.textSecondary)),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:theye_ui/theye_ui.dart';

import 'cloud_sync.dart';
import 'pos_config.dart';

/// One extra question a product wants to ask during setup.
typedef PosSetupStep = ({String label, String heading, String blurb, Widget body});

/// First-run setup, shared across the till products.
///
/// The questions that matter are the same everywhere — who is this company,
/// how do we reach them, what currency, what tax registration — so they live
/// here. A product adds its own steps through [extraSteps] rather than forking
/// the whole wizard, which is how the five existing products each ended up with
/// their own 700-900 line copy.
///
/// Shape is deliberately the same as those copies so the code reads familiar:
/// an `int _step`, parallel switches for validation and body, a save on every
/// advance, and `setupComplete = true` at the end.
class PosSetupWizard extends StatefulWidget {
  const PosSetupWizard({
    super.key,
    required this.productTitle,
    required this.onFinished,
    this.extraSteps = const [],
  });

  /// e.g. 'School Management'. Shown on the welcome step.
  final String productTitle;

  /// Built once setup completes.
  final WidgetBuilder onFinished;

  /// Product-specific questions, asked after the shared ones.
  final List<PosSetupStep> extraSteps;

  @override
  State<PosSetupWizard> createState() => _PosSetupWizardState();
}

class _PosSetupWizardState extends State<PosSetupWizard> {
  static const _stepWelcome = 0;
  static const _stepCompany = 1;
  static const _stepLogo = 2;
  static const _stepContact = 3;
  static const _stepMoney = 4;
  static const _stepBackup = 5;

  final _config = PosConfig.instance;
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _currency = TextEditingController(text: 'UGX');
  final _taxId = TextEditingController();
  final _vatRate = TextEditingController(text: '0');
  final _cloudUrl = TextEditingController();
  final _siteId = TextEditingController(text: 'main');

  /// Result of the last "Test connection", so the buyer finds out here rather
  /// than three weeks later when somebody asks for a report.
  String? _cloudTest;
  bool _cloudTesting = false;

  int _step = 0;
  String? _error;
  bool _busy = false;

  List<String> get _labels => [
    'Welcome',
    'Company',
    'Logo',
    'Contact',
    'Money',
    'Backup',
    ...widget.extraSteps.map((s) => s.label),
    'Finish',
  ];

  @override
  void dispose() {
    for (final c in [
      _name,
      _phone,
      _address,
      _currency,
      _taxId,
      _vatRate,
      _cloudUrl,
      _siteId,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _validate() {
    switch (_step) {
      case _stepCompany:
        return PosProfile.validateCompanyName(_name.text);
      case _stepContact:
        if (_phone.text.trim().isEmpty) return 'A contact number is required';
        return null;
      case _stepMoney:
        if (_currency.text.trim().isEmpty) return 'A currency is required';
        final rate = double.tryParse(_vatRate.text.trim());
        if (rate == null || rate < 0 || rate > 100) {
          return 'VAT rate must be a number between 0 and 100';
        }
        return null;
      case _stepBackup:
        // Choosing cloud backup and leaving the address blank is the exact
        // silence this step exists to break: it used to be possible to finish
        // setup in an online mode with the uplink disabled and nothing
        // anywhere saying so.
        if (_config.profile.usesCloud && _cloudUrl.text.trim().isEmpty) {
          return 'Enter your portal address, or choose "This computer only"';
        }
        return null;
      default:
        return null;
    }
  }

  Future<void> _next() async {
    final invalid = _validate();
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });

    final p = _config.profile;
    switch (_step) {
      case _stepCompany:
        p.companyName = _name.text.trim();
      case _stepContact:
        p.phonePrimary = _phone.text.trim();
        p.address = _address.text.trim();
      case _stepMoney:
        p.currency = _currency.text.trim().toUpperCase();
        p.taxId = _taxId.text.trim();
        p.vatRate = double.tryParse(_vatRate.text.trim()) ?? 0;
      case _stepBackup:
        p.portalUrl = _cloudUrl.text.trim();
        p.siteId = _siteId.text.trim().isEmpty ? 'main' : _siteId.text.trim();
    }
    await _config.save();

    if (_step == _labels.length - 1) {
      p.setupComplete = true;
      await _config.save();
      if (!mounted) return;
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute<void>(builder: widget.onFinished));
      return;
    }

    if (mounted) {
      setState(() {
        _step++;
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GlassLiquidTheme.currentBackground,
      body: Container(
        decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(GlassLiquidTheme.spacingXLarge),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: GlassCard(
                  padding: const EdgeInsets.all(GlassLiquidTheme.spacingXLarge),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Step ${_step + 1} of ${_labels.length} · ${_labels[_step]}',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          letterSpacing: 1.2,
                          color: GlassLiquidTheme.textTertiary,
                        ),
                      ),
                      const SizedBox(height: GlassLiquidTheme.spacingMedium),
                      ..._body(),
                      if (_error != null) ...[
                        const SizedBox(height: GlassLiquidTheme.spacingMedium),
                        Text(
                          _error!,
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            color: GlassLiquidTheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: GlassLiquidTheme.spacingXLarge),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (_step > 0)
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => setState(() => _step--),
                              child: const Text('Back'),
                            ),
                          const SizedBox(width: GlassLiquidTheme.spacingSmall),
                          GlassButton(
                            onPressed: _busy ? null : _next,
                            child: Text(
                              _step == _labels.length - 1 ? 'Finish' : 'Next',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _body() {
    final extraStart = _stepBackup + 1;
    final extraEnd = extraStart + widget.extraSteps.length;

    if (_step >= extraStart && _step < extraEnd) {
      final s = widget.extraSteps[_step - extraStart];
      return [_heading(s.heading), _para(s.blurb), const SizedBox(height: 16), s.body];
    }

    switch (_step) {
      case _stepWelcome:
        return [
          _heading('Set up ${widget.productTitle}'),
          _para(
            'A few questions, and this becomes your system. Nothing here is '
            'pre-filled with anyone else\'s details — the name, the logo and '
            'the numbers on every document are all yours.',
          ),
        ];

      case _stepCompany:
        return [
          _heading('What is the company called?'),
          _para(
            'Appears on every screen and every printed document. At least four '
            'characters, and short enough to sit in a receipt header.',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassInputField(controller: _name, labelText: 'Company name'),
        ];

      case _stepLogo:
        return [
          _heading('Your logo'),
          _para(
            'Optional, and changeable later from Settings. Until one is set, '
            'screens show your initials — never a logo belonging to anyone '
            'else.',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          LogoPicker(
            onImport: PosConfig.instance.importLogo,
            loadBytes: PosConfig.instance.logoBytes,
            initials: PosConfig.instance.profile.initials,
            fallbackIcon: Icons.storefront_rounded,
            specText: PosProfile.logoSpec,
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingLarge),
          _para(
            'A login image, shown beside the sign-in form. Also optional — '
            'without one, sign-in shows a plain themed background.',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          LogoPicker(
            label: 'login image',
            onImport: PosConfig.instance.importLoginImage,
            loadBytes: PosConfig.instance.loginImageBytes,
            fallbackIcon: Icons.image_outlined,
            specText: 'Any photo or artwork; shown behind the sign-in form.',
            onChanged: () => setState(() {}),
          ),
        ];

      case _stepContact:
        return [
          _heading('How do people reach you?'),
          _para('Printed on receipts and statements.'),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassInputField(controller: _phone, labelText: 'Phone'),
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          GlassInputField(controller: _address, labelText: 'Address'),
        ];

      case _stepMoney:
        return [
          _heading('Currency and tax'),
          _para(
            'A VAT rate of 0 means no tax lines are posted at all — leave it '
            'there if the company is not registered.',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassInputField(controller: _currency, labelText: 'Currency code'),
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          GlassInputField(
            controller: _taxId,
            labelText: 'Tax registration (TIN), if any',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          GlassInputField(controller: _vatRate, labelText: 'VAT rate %'),
        ];

      case _stepBackup:
        final online = _config.profile.usesCloud;
        return [
          _heading('Backup'),
          _para(
            'This system keeps your data on this computer and works with no '
            'internet at all. It can also keep a copy in your own cloud '
            'database, which is what the phone app and the web dashboard '
            'read.\n\n'
            'The copy is one-way: this computer writes, the cloud follows. '
            'Losing the connection costs you the copy, never the till.',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassSegmented<bool>(
            selected: online,
            options: const [
              (false, 'This computer only', Icons.storage_rounded),
              (true, 'Also keep a cloud copy', Icons.cloud_upload_outlined),
            ],
            onChanged: (v) => setState(() {
              _config.profile.mode =
                  v ? OperationMode.both : OperationMode.offlineOnly;
              _cloudTest = null;
            }),
          ),
          if (online) ...[
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
            GlassInputField(
              controller: _cloudUrl,
              labelText: 'Your portal address',
              hintText: 'https://yourcompany.7void.uk',
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            GlassInputField(
              controller: _siteId,
              labelText: 'Name for this branch, in one word',
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            _para(
              'Two shops can share one cloud database. The branch name is how '
              'their rows are told apart, so give each shop its own and do '
              'not change it later.',
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            Row(
              children: [
                GlassActionButton(
                  icon: Icons.wifi_tethering,
                  label: _cloudTesting ? 'Testing…' : 'Test connection',
                  onPressed: _testCloud,
                ),
                const SizedBox(width: GlassLiquidTheme.spacingMedium),
                if (_cloudTest != null)
                  Expanded(
                    child: Text(
                      _cloudTest!,
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: _cloudTest == 'Connected.'
                            ? GlassLiquidTheme.success
                            : GlassLiquidTheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ];

      default:
        return [
          _heading('Ready'),
          _para(
            'Sign in with username "manager" and password "manager", then '
            'change that immediately from the Staff screen. Anyone who can '
            'reach this machine can sign in until you do.\n\n'
            'Everything you have just entered can be corrected later in '
            'Settings.',
          ),
        ];
    }
  }

  /// Tries the address now, so a wrong one is found here rather than in three
  /// weeks when somebody asks why the dashboard is empty.
  ///
  /// The wizard checks the address only. Linking the machine needs the
  /// manager's portal password, and asking for that in the middle of first-run
  /// setup — before the buyer has necessarily created the account — would put
  /// a wall where there should be a question. Settings has the link step, and
  /// the status line says plainly that nothing is being backed up until it is
  /// done.
  Future<void> _testCloud() async {
    if (_cloudTesting) return;
    setState(() {
      _cloudTesting = true;
      _cloudTest = null;
    });
    _config.profile.portalUrl = _cloudUrl.text.trim();
    final failure = await CloudSync.instance.test();
    if (!mounted) return;
    setState(() {
      _cloudTesting = false;
      _cloudTest = failure ?? 'Connected.';
    });
  }

  Widget _heading(String text) => Text(
    text,
    style: GoogleFonts.poppins(
      fontSize: 24,
      fontWeight: FontWeight.w600,
      color: GlassLiquidTheme.textPrimary,
    ),
  );

  Widget _para(String text) => Padding(
    padding: const EdgeInsets.only(top: GlassLiquidTheme.spacingSmall),
    child: Text(
      text,
      style: GoogleFonts.poppins(
        fontSize: 14,
        height: 1.5,
        color: GlassLiquidTheme.textTertiary,
      ),
    ),
  );
}

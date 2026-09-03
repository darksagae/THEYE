import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:theye_receipts/theye_receipts.dart';
import 'package:theye_ui/theye_ui.dart';

import 'cloud_sync.dart';
import 'pos_config.dart';
import 'pos_core_schema.dart';
import 'session.dart';
import 'support.dart';

/// Company details, the logo, and the look of this machine.
///
/// Added because none of the products built on this package had a Settings
/// screen at all. Everything the setup wizard collected was therefore write-once:
/// a company that mistyped its phone number, moved premises, or registered for
/// VAT later had no way to correct any of it short of editing
/// `company/pos_profile.json` by hand.
class PosSettingsScreen extends StatefulWidget {
  const PosSettingsScreen({
    super.key,
    required this.database,
    this.extraSections = const [],
  });

  /// Used only to write an audit entry when settings change — who changed the
  /// company's tax number is exactly the sort of thing a manager later has to
  /// answer for.
  final Future<dynamic> Function() database;

  /// Panels a product adds to its own Settings, shown above Appearance.
  ///
  /// Every till shares this screen, and most of what it holds — company name,
  /// contact, currency, tax — is genuinely the same everywhere. What is not is
  /// product-specific: a school has to say whether it is primary or secondary,
  /// and no other product has an opinion about that. This is the seam for it,
  /// so School does not need a Settings tab of its own sitting next to this
  /// one and answering half the same questions.
  ///
  /// Empty for the products that need nothing, which is why it is additive.
  final List<Widget> extraSections;

  @override
  State<PosSettingsScreen> createState() => _PosSettingsScreenState();
}

class _PosSettingsScreenState extends State<PosSettingsScreen> {
  final _config = PosConfig.instance;

  late final _name = TextEditingController(text: _config.profile.companyName);
  late final _phone = TextEditingController(text: _config.profile.phonePrimary);
  late final _address = TextEditingController(text: _config.profile.address);
  late final _email = TextEditingController(text: _config.profile.email);
  late final _cloudUrl = TextEditingController(
    text: _config.profile.portalUrl,
  );
  // Linking asks for the manager's portal account. Neither is stored: the
  // password is used once and the reply carries a token instead.
  final _linkUser = TextEditingController();
  final _linkPass = TextEditingController();
  late final _siteId = TextEditingController(text: _config.profile.siteId);
  String? _cloudMessage;
  bool _cloudBusy = false;
  late final _currency = TextEditingController(text: _config.profile.currency);
  late final _taxId = TextEditingController(text: _config.profile.taxId);
  late final _vatRate = TextEditingController(
    text: _config.profile.vatRate.toStringAsFixed(0),
  );

  String? _error;
  String? _saved;

  @override
  void dispose() {
    for (final c in [
      _name,
      _phone,
      _address,
      _email,
      _currency,
      _taxId,
      _vatRate,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final invalid = PosProfile.validateCompanyName(_name.text);
    if (invalid != null) {
      setState(() {
        _error = invalid;
        _saved = null;
      });
      return;
    }
    final rate = double.tryParse(_vatRate.text.trim());
    if (rate == null || rate < 0 || rate > 100) {
      setState(() {
        _error = 'VAT rate must be a number between 0 and 100';
        _saved = null;
      });
      return;
    }

    final p = _config.profile
      ..companyName = _name.text.trim()
      ..phonePrimary = _phone.text.trim()
      ..address = _address.text.trim()
      ..email = _email.text.trim()
      ..currency = _currency.text.trim().toUpperCase()
      ..taxId = _taxId.text.trim()
      ..vatRate = rate;
    await _config.save();

    final d = await widget.database();
    await PosCoreSchema.audit(
      d,
      operator: Session.instance.username,
      action: 'settings-changed',
      details: p.companyName,
    );

    if (!mounted) return;
    setState(() {
      _error = null;
      _saved = 'Saved.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.settings,
        title: 'Settings',
        actions: [
          GlassActionButton(icon: Icons.save, label: 'Save', onPressed: _save),
        ],
      ),
      child: ListView(
        children: [
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _section('Your logo'),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                // setState so the preview and the sidebar pick it up at once.
                LogoPicker(
                  onImport: PosConfig.instance.importLogo,
                  loadBytes: PosConfig.instance.logoBytes,
                  initials: PosConfig.instance.profile.initials,
                  fallbackIcon: Icons.storefront_rounded,
                  specText: PosProfile.logoSpec,
                  onChanged: () => setState(() {}),
                ),
              ],
            ),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _section('Login image'),
                Text(
                  'Shown beside the sign-in form. Optional — without one, '
                  'sign-in shows a plain themed background.',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                LogoPicker(
                  label: 'login image',
                  onImport: PosConfig.instance.importLoginImage,
                  loadBytes: PosConfig.instance.loginImageBytes,
                  fallbackIcon: Icons.image_outlined,
                  specText:
                      'Any photo or artwork; shown behind the sign-in form.',
                  onChanged: () => setState(() {}),
                ),
              ],
            ),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _section('Company'),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassInputField(controller: _name, labelText: 'Company name'),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassInputField(controller: _phone, labelText: 'Phone'),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassInputField(controller: _address, labelText: 'Address'),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassInputField(controller: _email, labelText: 'Email'),
              ],
            ),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _section('Currency and tax'),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassInputField(
                  controller: _currency,
                  labelText: 'Currency code',
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassInputField(
                  controller: _taxId,
                  labelText: 'Tax registration (TIN)',
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassInputField(controller: _vatRate, labelText: 'VAT rate %'),
                Padding(
                  padding: const EdgeInsets.only(
                    top: GlassLiquidTheme.spacingSmall,
                  ),
                  child: Text(
                    'A rate of 0 posts no tax lines at all.',
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: GlassLiquidTheme.textTertiary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final section in widget.extraSections) ...[
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
            section,
          ],
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _section('Receipt design'),
                Text(
                  'Twenty designs across four paper sizes. The roll sizes are '
                  'for a thermal till printer; A5 and A4 are for an office '
                  'printer or an emailed copy.',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                for (final paper in ReceiptPaper.values) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6, top: 4),
                    child: Text(
                      ReceiptFormatCatalog.onPaper(
                        paper,
                      ).first.paperLabel.toUpperCase(),
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1,
                        color: GlassLiquidTheme.textTertiary,
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: GlassLiquidTheme.spacingSmall,
                    runSpacing: GlassLiquidTheme.spacingSmall,
                    children: [
                      for (final f in ReceiptFormatCatalog.onPaper(paper))
                        _ChoiceChip(
                          label: f.title,
                          selected:
                              PosConfig.instance.profile.receiptFormat ==
                              f.id.name,
                          onTap: () async {
                            PosConfig.instance.profile.receiptFormat =
                                f.id.name;
                            await PosConfig.instance.save();
                            if (!mounted) return;
                            setState(() {});
                          },
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  ReceiptFormatCatalog.infoFor(
                    ReceiptFormatCatalog.byName(
                      PosConfig.instance.profile.receiptFormat,
                    ),
                  ).description,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _section('Appearance'),
                Text(
                  'This machine only. Colour is a preference here, not part of '
                  'the company profile, so two tills in one shop can differ.',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                GlassSegmented<ThemeMode>(
                  selected: theme.mode,
                  options: const [
                    (ThemeMode.light, 'Light', Icons.light_mode_outlined),
                    (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
                    (ThemeMode.system, 'System', Icons.contrast),
                  ],
                  onChanged: theme.setThemeMode,
                ),
                Padding(
                  padding: const EdgeInsets.only(
                    top: GlassLiquidTheme.spacingSmall,
                  ),
                  child: Text(
                    theme.mode == ThemeMode.system
                        ? 'Following this machine — currently '
                              '${theme.isDark ? 'dark' : 'light'}.'
                        : 'Fixed, whatever the machine is set to.',
                    style: GoogleFonts.poppins(
                      fontSize: 11,
                      color: GlassLiquidTheme.textDisabled,
                    ),
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Wrap(
                  spacing: GlassLiquidTheme.spacingSmall,
                  runSpacing: GlassLiquidTheme.spacingSmall,
                  children: [
                    for (final name in theme.availableThemes)
                      _ThemeSwatch(
                        name: name,
                        selected: theme.currentTheme == name,
                        onTap: () => theme.setTheme(name),
                      ),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Text(
                  'Hue',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                Slider(
                  min: 0,
                  max: 360,
                  value: theme.hue.clamp(0, 360),
                  onChanged: theme.setHue,
                ),
                Text(
                  'Depth',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                Slider(
                  min: 0,
                  max: 1,
                  value: theme.intensity.clamp(0, 1),
                  onChanged: theme.setIntensity,
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: theme.resetToDefault,
                    child: const Text('Reset appearance'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          _cloudPanel(),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _section('Help'),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  'For a problem with the software itself — something not '
                  'working, or a question this screen cannot answer.',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                // Selectable because the likely next step is typing it into a
                // phone, and an address you cannot copy is barely an address.
                SelectableText(
                  TheyeSupport.email,
                  style: GoogleFonts.poppins(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: GlassLiquidTheme.accentBlue,
                  ),
                ),
              ],
            ),
          ),
          if (_error != null || _saved != null)
            Padding(
              padding: const EdgeInsets.only(
                top: GlassLiquidTheme.spacingMedium,
              ),
              child: Text(
                _error ?? _saved!,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  color: _error != null
                      ? GlassLiquidTheme.error
                      : GlassLiquidTheme.success,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Cloud backup: what it is doing, and the two controls worth having.
  ///
  /// The state was previously invisible. `syncing`, `lastSyncAt` and
  /// `lastError` all existed on the sync and nothing anywhere read them, so an
  /// uplink that had been failing for a week looked exactly like one that was
  /// working — right up until somebody opened the dashboard and found it three
  /// weeks stale.
  Widget _cloudPanel() {
    final sync = CloudSync.instance;
    final online = _config.profile.usesCloud;

    return AnimatedBuilder(
      animation: sync,
      builder: (context, _) => GlassPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _section('Cloud backup'),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            Row(
              children: [
                Icon(
                  sync.lastError != null
                      ? Icons.cloud_off_rounded
                      : online
                          ? Icons.cloud_done_rounded
                          : Icons.storage_rounded,
                  size: 18,
                  color: sync.lastError != null
                      ? GlassLiquidTheme.error
                      : GlassLiquidTheme.textTertiary,
                ),
                const SizedBox(width: GlassLiquidTheme.spacingSmall),
                Expanded(
                  child: Text(
                    sync.statusLine,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: sync.lastError != null
                          ? GlassLiquidTheme.error
                          : GlassLiquidTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
            GlassSegmented<bool>(
              selected: online,
              options: const [
                (false, 'This computer only', Icons.storage_rounded),
                (true, 'Also keep a cloud copy', Icons.cloud_upload_outlined),
              ],
              onChanged: (v) async {
                setState(() {
                  _config.profile.mode =
                      v ? OperationMode.both : OperationMode.offlineOnly;
                  _cloudMessage = null;
                });
                await _config.save();
              },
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
              // Linking is its own step, and it is the only place a password
              // is typed. Once it is done this machine holds a token and the
              // password is not stored anywhere.
              if (!sync.isBound) ...[
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Text(
                  'Link this computer to your portal. Use the manager sign-in '
                  'you created there.',
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: GlassLiquidTheme.textSecondary,
                  ),
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassInputField(
                  controller: _linkUser,
                  labelText: 'Manager username',
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassInputField(
                  controller: _linkPass,
                  labelText: 'Password',
                  obscureText: true,
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassActionButton(
                  icon: Icons.link,
                  label: _cloudBusy ? 'Linking…' : 'Link this computer',
                  onPressed: _linkMachine,
                ),
              ],
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Wrap(
                spacing: GlassLiquidTheme.spacingSmall,
                runSpacing: GlassLiquidTheme.spacingSmall,
                children: [
                  GlassActionButton(
                    icon: Icons.wifi_tethering,
                    label: 'Test connection',
                    onPressed: () => _cloudAction(sync.test),
                  ),
                  if (sync.isBound)
                    GlassActionButton(
                      icon: Icons.link_off,
                      label: 'Unlink this computer',
                      onPressed: _unlinkMachine,
                    ),
                  GlassActionButton(
                    icon: Icons.cloud_upload_outlined,
                    label: _cloudBusy ? 'Sending…' : 'Back up now',
                    onPressed: () => _cloudAction(sync.pushAll),
                  ),
                  // The return journey, on its own button as well as on the
                  // timer. Somebody who has just done an evening's work on
                  // the web and walked back to the counter should not have to
                  // wait ten minutes to see it, and telling them to restart
                  // the app is not an answer.
                  GlassActionButton(
                    icon: Icons.cloud_download_outlined,
                    label: _cloudBusy ? 'Fetching…' : 'Fetch my work',
                    onPressed: () => _cloudAction(sync.pullAll),
                  ),
                  // The repair path. Every statement is an upsert, so a full
                  // re-send makes a doubted cloud copy right again — and
                  // forgetting the resume positions first is what makes it a
                  // genuinely full one after the cloud has been restored from
                  // a backup and is behind where the till thinks it is.
                  GlassActionButton(
                    icon: Icons.restart_alt,
                    label: 'Send everything again',
                    onPressed: () => _cloudAction(() async {
                      await sync.forgetProgress();
                      return sync.pushAll(full: true);
                    }),
                  ),
                ],
              ),
              if (_cloudMessage != null) ...[
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  _cloudMessage!,
                  style: GoogleFonts.poppins(
                    fontSize: 12,
                    color: _cloudMessage == 'Done.'
                        ? GlassLiquidTheme.success
                        : GlassLiquidTheme.error,
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  /// Binds this machine to the company's portal and stores the token it gets
  /// back.
  ///
  /// The password goes over the wire once and is never written down: what is
  /// kept is a token scoped to this machine, which the owner can revoke from
  /// the control app without touching anybody's password.
  Future<void> _linkMachine() async {
    if (_cloudBusy) return;
    setState(() {
      _cloudBusy = true;
      _cloudMessage = null;
    });

    _config.profile.portalUrl = _cloudUrl.text.trim();
    _config.profile.siteId =
        _siteId.text.trim().isEmpty ? 'main' : _siteId.text.trim();
    if (_config.profile.machineId.trim().isEmpty) {
      // Stable for the life of the install, and distinct per till so two
      // machines at one company do not claim to be each other.
      _config.profile.machineId =
          '${_config.profile.siteId}-'
          '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    }
    await _config.save();

    final result = await CloudSync.instance.bind(
      portal: _config.profile.portalUrl,
      username: _linkUser.text.trim(),
      password: _linkPass.text,
      machineName: _config.profile.siteId,
    );
    if (result.error == null && result.token != null) {
      _config.profile.cloudToken = result.token!;
      await _config.save();
      _linkPass.clear();
    }
    if (!mounted) return;
    setState(() {
      _cloudBusy = false;
      _cloudMessage = result.error ?? 'Linked to ${result.companyName}.';
    });
  }

  /// Forgets the token. The machine stays registered at the portal until an
  /// owner removes it there, which is the half of revocation that has to live
  /// on the other side to be worth anything.
  Future<void> _unlinkMachine() async {
    _config.profile.cloudToken = '';
    await _config.save();
    if (!mounted) return;
    setState(() => _cloudMessage = 'This computer is no longer linked.');
  }

  /// Saves what was typed before trying it — otherwise Test connection would
  /// test the address that was there before the operator corrected it.
  Future<void> _cloudAction(Future<String?> Function() run) async {
    if (_cloudBusy) return;
    setState(() {
      _cloudBusy = true;
      _cloudMessage = null;
    });
    _config.profile.portalUrl = _cloudUrl.text.trim();
    _config.profile.siteId =
        _siteId.text.trim().isEmpty ? 'main' : _siteId.text.trim();
    await _config.save();
    final failure = await run();
    if (!mounted) return;
    setState(() {
      _cloudBusy = false;
      _cloudMessage = failure ?? 'Done.';
    });
  }

  Widget _section(String text) => Text(
    text,
    style: GoogleFonts.poppins(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      color: GlassLiquidTheme.textPrimary,
    ),
  );
}

/// A pill that is either chosen or not.
///
/// Local rather than in `theye_ui` because it is the only place so far that
/// needs one; it moves there the second time somebody wants it.
class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusLarge),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: selected
            ? GlassLiquidTheme.accentBlue.withValues(alpha: 0.22)
            : GlassLiquidTheme.surfaceSunken,
        borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusLarge),
        border: Border.all(
          color: selected
              ? GlassLiquidTheme.accentBlue
              : GlassLiquidTheme.borderSubtle,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected) ...[
            Icon(Icons.check, size: 14, color: GlassLiquidTheme.textPrimary),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: GoogleFonts.poppins(
              fontSize: 12.5,
              color: GlassLiquidTheme.textPrimary,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      ),
    ),
  );
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? GlassLiquidTheme.surfaceSelected
              : GlassLiquidTheme.surfaceSubtle,
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          border: Border.all(
            color: selected
                ? GlassLiquidTheme.accentBlue
                : GlassLiquidTheme.borderSubtle,
            width: selected ? 2 : 1,
          ),
        ),
        child: Text(
          name.replaceAll('_', ' '),
          style: GoogleFonts.poppins(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
      ),
    );
  }
}

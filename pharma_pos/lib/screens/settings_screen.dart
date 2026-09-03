import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:theye_receipts/theye_receipts.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/pos_config.dart';
import '../config/theye_storage.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import 'package:theye_pos/cloud.dart';
import 'staff_shifts_screen.dart';
import 'package:theye_ui/theme.dart';

/// Settings = theme (the one thing shared with the Car Sales frame) +
/// change my credentials + company profile basics.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _date = DateFormat('dd MMM yyyy');

  /// The Theye password guards the company settings. Only somebody who knows
  /// the current one can change it — if it is lost, 7VoidLabs resets it.
  Future<void> _theyePasswordDialog() async {
    final profile = PosConfig.instance.profile;
    final current = TextEditingController();
    final fresh = TextEditingController();
    final confirm = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.shieldHalved,
        title: 'Security centre',
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (profile.hasTheyePassword)
                GlassField(
                    controller: current,
                    label: 'Current Theye password',
                    obscureText: true,
                    autofocus: true),
              GlassField(
                  controller: fresh,
                  label: 'New Theye password',
                  obscureText: true,
                  autofocus: !profile.hasTheyePassword),
              GlassField(
                  controller: confirm,
                  label: 'Confirm new password',
                  obscureText: true),
              Text(
                'Forgot the Theye password? Nobody in your company can reset '
                'it. Contact 7VoidLabs at portal.theye.7void.uk or '
                'support@7void.uk and prove ownership of this installation.',
                style: GoogleFonts.poppins(
                    fontSize: 11, color: GlassLiquidTheme.textTertiary),
              ),
            ]),
        actions: [
          GlassDialogButton(
              label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
          GlassDialogButton(
            primary: true,
            label: 'Save',
            icon: FontAwesomeIcons.floppyDisk,
            onPressed: () async {
              void toast(String m) => ScaffoldMessenger.of(ctx)
                  .showSnackBar(SnackBar(content: Text(m)));
              if (profile.hasTheyePassword &&
                  !profile.checkTheyePassword(current.text)) {
                return toast('The current Theye password is wrong');
              }
              if (fresh.text.length < 4) {
                return toast('The new password must be at least 4 characters');
              }
              if (fresh.text != confirm.text) {
                return toast('The two passwords do not match');
              }
              profile.setTheyePassword(fresh.text);
              await PosConfig.instance.save();
              await PosDatabase.instance
                  .audit(Session.instance.username, 'theye_password_change');
              if (ctx.mounted) Navigator.pop(ctx);
              setState(() {});
            },
          ),
        ],
      ),
    );
  }

  Future<void> _changeMyCredentials() async {
    final s = Session.instance;
    final username = TextEditingController(text: s.username);
    final password = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.key,
        title: 'Change my username & password',
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassField(
                  controller: username,
                  label: 'New username',
                  autofocus: true),
              GlassField(
                  controller: password,
                  label: 'New password',
                  obscureText: true),
              Text(
                'Note: the manager can always view current staff credentials '
                'under Settings → Staff & Shifts.',
                style: GoogleFonts.poppins(
                    fontSize: 11, color: GlassLiquidTheme.textTertiary),
              ),
            ]),
        actions: [
          GlassDialogButton(
              label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
          GlassDialogButton(
            primary: true,
            label: 'Save',
            icon: FontAwesomeIcons.floppyDisk,
            onPressed: () async {
              final u = username.text.trim();
              final p = password.text;
              if (u.isEmpty || p.isEmpty) return;
              final d = await PosDatabase.instance.db;
              await d.update(
                  'staff',
                  {
                    'username': u,
                    'password_hash': hashPassword(p),
                    'password_plain': p,
                  },
                  where: 'id = ?',
                  whereArgs: [s.staffId]);
              await PosDatabase.instance
                  .audit(s.username, 'credentials_change', 'now $u');
              s.username = u;
              if (ctx.mounted) Navigator.pop(ctx);
              setState(() {});
            },
          ),
        ],
      ),
    );
  }

  /// Name this till's branch. All tills of one business share a Neon DB; the
  /// branch id keeps each shop's rows apart in the control center.
  Future<void> _branchDialog() async {
    final p = PosConfig.instance.profile;
    final id = TextEditingController(text: p.branchId);
    final name = TextEditingController(text: p.branchName);
    await showDialog(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.codeBranch,
        title: 'Branch',
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassField(
                  controller: id,
                  label: 'Branch id (short code)',
                  hint: 'e.g. kampala, entebbe — lowercase, no spaces'),
              GlassField(controller: name, label: 'Branch name'),
              const SizedBox(height: 6),
              Text(
                'Give each shop a different id. Keep it stable — changing it '
                'starts a new branch in the cloud.',
                style: GoogleFonts.poppins(
                    fontSize: 11, color: GlassLiquidTheme.textTertiary),
              ),
            ]),
        actions: [
          GlassDialogButton(
              label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
          GlassDialogButton(
            primary: true,
            label: 'Save',
            icon: FontAwesomeIcons.floppyDisk,
            onPressed: () async {
              final code = id.text.trim().toLowerCase().replaceAll(' ', '-');
              p.branchId = code.isEmpty ? 'main' : code;
              p.branchName =
                  name.text.trim().isEmpty ? 'Main Branch' : name.text.trim();
              await PosConfig.instance.save();
              await PosDatabase.instance
                  .audit(Session.instance.username, 'branch_config', p.branchId);
              if (ctx.mounted) Navigator.pop(ctx);
              setState(() {});
            },
          ),
        ],
      ),
    );
  }

  /// Point the till at the client's own Neon Postgres. Save the URL, prove it
  /// connects, then push the local tables up. The till keeps working offline
  /// either way — this only mirrors data to the cloud.
  Future<void> _cloudSyncDialog() async {
    final p = PosConfig.instance.profile;
    final url = TextEditingController(text: p.neonDatabaseUrl);
    final date = DateFormat('dd MMM yyyy HH:mm');

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          void toast(String m) => ScaffoldMessenger.of(ctx)
              .showSnackBar(SnackBar(content: Text(m)));
          Future<void> saveUrl() async {
            p.neonDatabaseUrl = url.text.trim();
            await PosConfig.instance.save();
          }

          return GlassDialog(
            width: 520,
            icon: FontAwesomeIcons.cloudArrowUp,
            title: 'Cloud sync (Neon)',
            content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GlassField(
                      controller: url,
                      label: 'Neon database URL',
                      hint: 'postgresql://user:pass@ep-xxx.neon.tech/neondb'),
                  const SizedBox(height: 6),
                  Text(
                    'Mode: ${p.mode.name}'
                    '${CloudSync.instance.lastSyncAt != null ? '  ·  last sync ${date.format(CloudSync.instance.lastSyncAt!)}' : ''}',
                    style: GoogleFonts.poppins(
                        fontSize: 11, color: GlassLiquidTheme.textTertiary),
                  ),
                  if (CloudSync.instance.lastError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Last error: ${CloudSync.instance.lastError}',
                          style: const TextStyle(
                              color: Colors.orangeAccent, fontSize: 11)),
                    ),
                  const SizedBox(height: 12),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    GlassActionButton(
                      icon: FontAwesomeIcons.plugCircleCheck,
                      label: 'Test connection',
                      onPressed: () async {
                        await saveUrl();
                        toast('Testing…');
                        final err = await CloudSync.instance.test();
                        toast(err ?? 'Connected to Neon successfully');
                      },
                    ),
                    GlassActionButton(
                      icon: FontAwesomeIcons.cloudArrowUp,
                      label: 'Sync now',
                      onPressed: () async {
                        await saveUrl();
                        toast('Syncing…');
                        final err = await CloudSync.instance.pushAll();
                        setD(() {});
                        toast(err ?? 'All records pushed to the cloud');
                      },
                    ),
                  ]),
                ]),
            actions: [
              GlassDialogButton(
                  label: 'Close', onPressed: () => Navigator.pop(ctx)),
              GlassDialogButton(
                primary: true,
                label: 'Save',
                icon: FontAwesomeIcons.floppyDisk,
                onPressed: () async {
                  await saveUrl();
                  await PosDatabase.instance
                      .audit(Session.instance.username, 'cloud_sync_config');
                  if (ctx.mounted) Navigator.pop(ctx);
                  setState(() {});
                },
              ),
            ],
          );
        },
      ),
    );
  }

  /// Configure how receipts reach customers: SMTP for e-mail, Africa's Talking
  /// for SMS. Blank fields simply leave that channel switched off.
  Future<void> _receiptDeliveryDialog() async {
    final p = PosConfig.instance.profile;
    final host = TextEditingController(text: p.smtpHost);
    final port = TextEditingController(text: p.smtpPort.toString());
    final smtpUser = TextEditingController(text: p.smtpUsername);
    final smtpPass = TextEditingController(text: p.smtpPassword);
    final fromEmail = TextEditingController(text: p.smtpFromEmail);
    final fromName = TextEditingController(text: p.smtpFromName);
    var ssl = p.smtpSsl;
    final smsUser = TextEditingController(text: p.smsUsername);
    final smsKey = TextEditingController(text: p.smsApiKey);
    final smsSender = TextEditingController(text: p.smsSenderId);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => GlassDialog(
          width: 460,
          icon: FontAwesomeIcons.paperPlane,
          title: 'Receipt delivery',
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionTitle('E-mail (SMTP)'),
                    GlassField(controller: host, label: 'SMTP host'),
                    GlassField(
                        controller: port,
                        label: 'Port (587 TLS / 465 SSL)',
                        keyboardType: TextInputType.number),
                    GlassField(controller: smtpUser, label: 'SMTP username'),
                    GlassField(
                        controller: smtpPass,
                        label: 'SMTP password',
                        obscureText: true),
                    GlassField(
                        controller: fromEmail, label: 'From e-mail address'),
                    GlassField(
                        controller: fromName, label: 'From name (optional)'),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('Use SSL (port 465)',
                          style: TextStyle(color: GlassLiquidTheme.textPrimary)),
                      value: ssl,
                      onChanged: (v) => setD(() => ssl = v),
                    ),
                    const SizedBox(height: 12),
                    _sectionTitle('SMS (Africa\'s Talking)'),
                    GlassField(
                        controller: smsUser,
                        label: 'Username (sandbox or live)'),
                    GlassField(
                        controller: smsKey,
                        label: 'API key',
                        obscureText: true),
                    GlassField(
                        controller: smsSender,
                        label: 'Sender ID / short code (optional)'),
                  ]),
            ),
          ),
          actions: [
            GlassDialogButton(
                label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
            GlassDialogButton(
              primary: true,
              label: 'Save',
              icon: FontAwesomeIcons.floppyDisk,
              onPressed: () async {
                p
                  ..smtpHost = host.text.trim()
                  ..smtpPort = int.tryParse(port.text.trim()) ?? 587
                  ..smtpUsername = smtpUser.text.trim()
                  ..smtpPassword = smtpPass.text
                  ..smtpFromEmail = fromEmail.text.trim()
                  ..smtpFromName = fromName.text.trim()
                  ..smtpSsl = ssl
                  ..smsUsername = smsUser.text.trim()
                  ..smsApiKey = smsKey.text.trim()
                  ..smsSenderId = smsSender.text.trim();
                await PosConfig.instance.save();
                await PosDatabase.instance
                    .audit(Session.instance.username, 'receipt_delivery_config');
                if (ctx.mounted) Navigator.pop(ctx);
                setState(() {});
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          text,
          style: GoogleFonts.poppins(
              fontSize: 16, fontWeight: FontWeight.w600, color: GlassLiquidTheme.textPrimary),
        ),
      );

  Widget _infoRow(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 150,
              child: Text(label,
                  style: GoogleFonts.poppins(
                      fontSize: 14, color: GlassLiquidTheme.textTertiary)),
            ),
            Expanded(
              child: Text(value,
                  style: GoogleFonts.poppins(
                      fontSize: 14,
                      color: GlassLiquidTheme.textPrimary,
                      fontWeight: FontWeight.w500)),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final profile = PosConfig.instance.profile;
    return GlassScreen(
      header: const GlassHeader(icon: Icons.settings, title: 'Settings'),
      child: ListView(children: [
        GlassListCard(
          icon: FontAwesomeIcons.key,
          iconColor: GlassLiquidTheme.accentBlue,
          title: 'Change my username & password',
          subtitle: 'Signed in as ${Session.instance.username}',
          trailing: const Icon(Icons.arrow_forward_ios, size: 16),
          onTap: _changeMyCredentials,
        ),
        // Staff administration lives under Settings rather than as its own
        // sidebar tab — it is configuration, not day-to-day till work.
        if (Session.instance.isManager)
          GlassListCard(
            icon: FontAwesomeIcons.userClock,
            iconColor: GlassLiquidTheme.accentPurple,
            title: 'Staff & Shifts',
            subtitle: 'Register accounts, view credentials and login shifts',
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const StaffShiftsScreen())),
          ),
        GlassPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionTitle('Receipt design'),
            Text(
              'Twenty designs across four paper sizes. Pick the one that suits your '
              'printer: the roll sizes are for a thermal till printer, A5 and A4 for '
              'an office printer or an emailed copy.',
              style: GoogleFonts.poppins(fontSize: 12, color: GlassLiquidTheme.textSecondary),
            ),
            const SizedBox(height: 12),
            for (final paper in ReceiptPaper.values) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 6, top: 4),
                child: Text(
                  ReceiptFormatCatalog.onPaper(paper).first.paperLabel.toUpperCase(),
                  style: GoogleFonts.poppins(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: GlassLiquidTheme.textTertiary,
                      letterSpacing: 1),
                ),
              ),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final f in ReceiptFormatCatalog.onPaper(paper))
                  _ThemeChip(
                    label: f.title,
                    selected: PosConfig.instance.profile.receiptFormat == f.id.name,
                    onTap: () async {
                      PosConfig.instance.profile.receiptFormat = f.id.name;
                      await PosConfig.instance.save();
                      if (!mounted) return;
                      setState(() {});
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Receipts now print as "${f.title}"')),
                      );
                    },
                  ),
              ]),
            ],
            const SizedBox(height: 10),
            Text(
              ReceiptFormatCatalog.infoFor(ReceiptFormatCatalog
                      .byName(PosConfig.instance.profile.receiptFormat))
                  .description,
              style: GoogleFonts.poppins(
                  fontSize: 12, color: Colors.white60, fontStyle: FontStyle.italic),
            ),
          ]),
        ),
        GlassPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionTitle('Theme'),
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
              padding: const EdgeInsets.only(top: 8, bottom: 12),
              child: Text(
                theme.mode == ThemeMode.system
                    ? 'Following this computer \u2014 currently '
                          '${theme.isDark ? 'dark' : 'light'}.'
                    : 'Fixed, whatever the computer is set to.',
                style: GoogleFonts.poppins(
                  fontSize: 11,
                  color: GlassLiquidTheme.textDisabled,
                ),
              ),
            ),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final name in theme.availableThemes)
                _ThemeChip(
                  label: name.replaceAll('_', ' '),
                  selected: theme.currentTheme == name,
                  onTap: () => theme.setTheme(name),
                ),
            ]),
          ]),
        ),
        GlassPanel(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionTitle('Help'),
            Text(
              'For a problem with the software itself \u2014 something not '
              'working, or a question this screen cannot answer.',
              style: GoogleFonts.poppins(
                  fontSize: 12, color: GlassLiquidTheme.textTertiary),
            ),
            const SizedBox(height: 8),
            // Selectable because the likely next step is typing it into a
            // phone, and an address you cannot copy is barely an address.
            SelectableText(
              TheyeSupport.email,
              style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: GlassLiquidTheme.accentBlue),
            ),
          ]),
        ),
        if (Session.instance.isManager)
          GlassListCard(
            icon: FontAwesomeIcons.codeBranch,
            iconColor: GlassLiquidTheme.accentPurple,
            title: 'Branch',
            subtitle: '${profile.branchName} · id ${profile.branchId}',
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: _branchDialog,
          ),
        if (Session.instance.isManager)
          GlassListCard(
            icon: FontAwesomeIcons.cloudArrowUp,
            iconColor: GlassLiquidTheme.accentBlue,
            title: 'Cloud sync (Neon)',
            subtitle: profile.neonDatabaseUrl.isEmpty
                ? 'Not configured — tap to add your Neon database URL'
                : 'Configured · mode ${profile.mode.name}',
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: _cloudSyncDialog,
          ),
        if (Session.instance.isManager)
          GlassListCard(
            icon: FontAwesomeIcons.paperPlane,
            iconColor: GlassLiquidTheme.accentTeal,
            title: 'Receipt delivery',
            subtitle: [
              profile.emailConfigured ? 'E-mail on' : 'E-mail off',
              profile.smsConfigured ? 'SMS on' : 'SMS off',
            ].join(' · '),
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: _receiptDeliveryDialog,
          ),
        if (Session.instance.isManager)
          GlassListCard(
            icon: FontAwesomeIcons.shieldHalved,
            iconColor: GlassLiquidTheme.accentOrange,
            title: 'Security centre',
            subtitle: profile.hasTheyePassword
                ? 'Theye password is set — tap to change it'
                : 'No Theye password set — tap to set one',
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: _theyePasswordDialog,
          ),
        GlassPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionTitle('Company profile'),
            _infoRow('Company', profile.companyName),
            _infoRow('Address', profile.addressLine),
            _infoRow(
                'City / country',
                [profile.city, profile.country]
                    .where((s) => s.isNotEmpty)
                    .join(', ')),
            _infoRow('Currency', profile.currency),
            _infoRow(
                'Phone / mobile',
                [profile.phone1, profile.phone2]
                    .where((s) => s.isNotEmpty)
                    .join(' · ')),
            _infoRow('Tax no.', profile.taxNo),
            _infoRow('E-mail', profile.email),
            _infoRow('Website', profile.websiteDomain),
            _infoRow('Mode', profile.mode.name),
            _infoRow('Barcode printer',
                profile.barcodeLabelPrinter ? 'Yes' : 'No'),
            _infoRow('Barcode scanner', profile.barcodeScanner ? 'Yes' : 'No'),
            _infoRow('Receipt footer', profile.receiptFooter),
            const SizedBox(height: 6),
            Text(
              'Re-run details are editable by 7VoidLabs support; barcode '
              'answers can be flipped here in a future update.',
              style: GoogleFonts.poppins(
                  fontSize: 11, color: GlassLiquidTheme.textTertiary),
            ),
          ]),
        ),
        GlassPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionTitle('Books, tax & data'),
            _infoRow(
                'Financial year from',
                profile.financialYearGenesis == null
                    ? '—'
                    : _date.format(profile.financialYearGenesis!)),
            _infoRow(
                'Books from',
                profile.booksYearGenesis == null
                    ? '—'
                    : _date.format(profile.booksYearGenesis!)),
            _infoRow('Tax', profile.taxEnabled ? 'Enabled' : 'Disabled'),
            if (profile.taxEnabled) ...[
              _infoRow('TIN', profile.tin),
              _infoRow('TRN', profile.trn),
              _infoRow(
                  'Registered',
                  profile.taxRegistrationDate == null
                      ? '—'
                      : _date.format(profile.taxRegistrationDate!)),
              _infoRow('Period', profile.taxPeriod.name),
            ],
            _infoRow('Data folder', TheyeStorage.defaultRootPath()),
          ]),
        ),
      ]),
    );
  }
}

/// Theme picker chip in the glass language — ChoiceChip renders as an opaque
/// Material pill and reads as foreign on these panels.
class _ThemeChip extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_ThemeChip> createState() => _ThemeChipState();
}

class _ThemeChipState extends State<_ThemeChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: _hover
                ? kGlassHoverFill
                : (active
                    ? GlassLiquidTheme.accentBlue.withOpacity(0.2)
                    : Colors.white.withOpacity(0.08)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _hover
                  ? kGlassHoverBorder
                  : (active
                      ? GlassLiquidTheme.accentBlue.withOpacity(0.5)
                      : Colors.white.withOpacity(0.25)),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (active) ...[
                Icon(Icons.check,
                    size: 14, color: _hover ? Colors.black : GlassLiquidTheme.textPrimary),
                const SizedBox(width: 6),
              ],
              Text(
                widget.label,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                  color: _hover ? Colors.black : GlassLiquidTheme.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

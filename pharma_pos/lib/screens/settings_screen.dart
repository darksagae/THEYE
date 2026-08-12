import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../config/pos_config.dart';
import '../config/theye_storage.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/cloud_sync.dart';
import '../theme/glass_liquid_theme.dart';
import '../theme/theme_provider.dart';
import '../widgets/glass_ui.dart';
import 'staff_shifts_screen.dart';

/// Settings = theme + credentials + branch identity + installation overrides.
///
/// The setup wizard writes [PosProfile] on first run; managers revise those
/// same fields here afterward. Pharma keeps cloud sync, receipt delivery and
/// the Theye password alongside the agri-style initial settings editor.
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
                'it. Contact 7VoidLabs at portal.7void.uk or '
                'support@7void.uk and prove ownership of this installation.',
                style: GoogleFonts.poppins(
                    fontSize: 11, color: Colors.white.withOpacity(0.5)),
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
                    fontSize: 11, color: Colors.white.withOpacity(0.5)),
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

  /// Branch identity dialog — id (stable PK), code (unique slug), name.
  Future<void> _branchDialog() async {
    final p = PosConfig.instance.profile;
    final id = TextEditingController(text: p.branchId);
    final code = TextEditingController(text: p.branchCode);
    final name = TextEditingController(text: p.branchName);
    var unlockId = false;
    String? codeError;
    String? nameError;
    String? idError;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => GlassDialog(
          width: 520,
          icon: FontAwesomeIcons.codeBranch,
          title: 'Branch identity',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Primary key for future admin control-panel multi-branch '
                'management. Branch id and branch code must stay unique '
                'within this business.',
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  color: Colors.white.withOpacity(0.55),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              GlassField(
                controller: id,
                label: 'Branch id',
                enabled: unlockId,
                helper: unlockId
                    ? 'Changing this starts a new branch in the cloud.'
                    : 'Locked — unlock only if you know what you are doing.',
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setLocal(() => unlockId = !unlockId),
                  child: Text(
                    unlockId ? 'Keep id locked' : 'Unlock branch id',
                    style: GoogleFonts.poppins(fontSize: 12),
                  ),
                ),
              ),
              if (idError != null)
                Text(idError!,
                    style: const TextStyle(color: Color(0xFFF87171))),
              GlassField(
                controller: code,
                label: 'Branch code',
                hint: 'e.g. kampala',
                helper: 'Short unique slug for this shop.',
              ),
              if (codeError != null)
                Text(codeError!,
                    style: const TextStyle(color: Color(0xFFF87171))),
              GlassField(
                controller: name,
                label: 'Branch display name',
              ),
              if (nameError != null)
                Text(nameError!,
                    style: const TextStyle(color: Color(0xFFF87171))),
            ],
          ),
          actions: [
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.pop(ctx),
            ),
            GlassDialogButton(
              primary: true,
              label: 'Save',
              icon: FontAwesomeIcons.floppyDisk,
              onPressed: () async {
                final codeErr = PosConfig.validateBranchCode(code.text);
                final nameErr = PosConfig.validateBranchName(name.text);
                final nextId = id.text.trim();
                final idErr = nextId.isEmpty ? 'Branch id is required' : null;
                if (codeErr != null || nameErr != null || idErr != null) {
                  setLocal(() {
                    codeError = codeErr;
                    nameError = nameErr;
                    idError = idErr;
                  });
                  return;
                }
                p.branchId = nextId;
                p.branchCode = PosConfig.normalizeBranchCode(code.text);
                p.branchName = name.text.trim();
                PosConfig.ensureBranchIdentity(p);
                await PosConfig.instance.save();
                await PosDatabase.instance.audit(
                  Session.instance.username,
                  'branch_config',
                  '${p.branchId}|${p.branchCode}',
                );
                if (ctx.mounted) Navigator.pop(ctx);
                setState(() {});
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Full installation/setup override editor — same PosConfig fields the
  /// wizard wrote on first run.
  Future<void> _setupOverridesDialog() async {
    final p = PosConfig.instance.profile;
    final company = TextEditingController(text: p.companyName);
    final tagline = TextEditingController(text: p.tagline);
    final address = TextEditingController(text: p.addressLine);
    final phone1 = TextEditingController(text: p.phone1);
    final phone2 = TextEditingController(text: p.phone2);
    final email = TextEditingController(text: p.email);
    final footer = TextEditingController(text: p.receiptFooter);
    final currency = TextEditingController(text: p.currency);
    final vatRate = TextEditingController(text: p.vatRate.toString());
    final tin = TextEditingController(text: p.tin);
    final trn = TextEditingController(text: p.trn);
    final lowStock = TextEditingController(
      text: p.defaultLowStockThreshold.toString(),
    );
    final branchCode = TextEditingController(text: p.branchCode);
    final branchName = TextEditingController(text: p.branchName);
    final websiteDomain = TextEditingController(text: p.websiteDomain);

    var taxEnabled = p.taxEnabled;
    var barcodePrinter = p.barcodeLabelPrinter;
    var barcodeScanner = p.barcodeScanner;
    var cashDrawerEnabled = p.cashDrawerEnabled;
    var purchaseOrdersEnabled = p.purchaseOrdersEnabled;
    var mode = p.mode;
    var sellingMode = p.sellingMode;
    var controlCenter = p.controlCenter;
    var websiteEnabled = p.websiteEnabled;
    var logoPath = p.logoPath;
    var loginImagePath = p.loginImagePath;
    String? formError;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          Future<void> pickLogo() async {
            final r = await FilePicker.platform.pickFiles(
              type: FileType.custom,
              allowedExtensions: const ['png', 'jpg', 'jpeg'],
            );
            final path = r?.files.single.path;
            if (path == null) return;
            final saved = await PosConfig.instance.importLogo(path);
            setLocal(() => logoPath = saved);
          }

          Future<void> pickLogin() async {
            final r = await FilePicker.platform.pickFiles(
              type: FileType.custom,
              allowedExtensions: const ['png', 'jpg', 'jpeg'],
            );
            final path = r?.files.single.path;
            if (path == null) return;
            final saved = await PosConfig.instance.importLoginImage(path);
            setLocal(() => loginImagePath = saved);
          }

          Widget switchRow(
            String title,
            String subtitle,
            bool value,
            ValueChanged<bool> onChanged,
          ) {
            return SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: value,
              activeThumbColor: GlassLiquidTheme.accentGreen,
              title: Text(
                title,
                style: GoogleFonts.poppins(color: Colors.white, fontSize: 14),
              ),
              subtitle: Text(
                subtitle,
                style: GoogleFonts.poppins(
                  color: Colors.white.withOpacity(0.5),
                  fontSize: 11,
                ),
              ),
              onChanged: onChanged,
            );
          }

          return GlassDialog(
            width: 560,
            icon: FontAwesomeIcons.sliders,
            title: 'Installation / setup overrides',
            content: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.7,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Revise values from the first-run setup wizard. '
                      'Saves to the same PosConfig profile the till uses '
                      'for receipts, tax and branch sync.',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: Colors.white.withOpacity(0.55),
                        height: 1.4,
                      ),
                    ),
                    if (formError != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        formError!,
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: const Color(0xFFF87171),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    _dialogSection('Company'),
                    GlassField(controller: company, label: 'Company name'),
                    GlassField(
                      controller: tagline,
                      label: 'Tagline (optional)',
                    ),
                    GlassField(controller: address, label: 'Address'),
                    GlassField(controller: phone1, label: 'Phone'),
                    GlassField(
                      controller: phone2,
                      label: 'Phone 2 (optional)',
                    ),
                    GlassField(
                      controller: email,
                      label: 'E-mail (optional)',
                    ),
                    _dialogSection('Branch'),
                    GlassField(
                      controller: branchCode,
                      label: 'Branch code',
                      hint: 'e.g. kampala',
                      helper:
                          'Unique slug. Branch id (${p.branchId}) stays '
                          'stable — change it under Branch identity.',
                    ),
                    GlassField(
                      controller: branchName,
                      label: 'Branch display name',
                    ),
                    _dialogSection('Receipt & pricing defaults'),
                    GlassField(
                      controller: footer,
                      label: 'Receipt footer',
                    ),
                    GlassField(
                      controller: currency,
                      label: 'Currency',
                      hint: 'UGX',
                    ),
                    GlassField(
                      controller: lowStock,
                      label: 'Default low-stock threshold',
                      keyboardType: TextInputType.number,
                    ),
                    _dialogSection('VAT & tax'),
                    switchRow(
                      'I charge VAT',
                      'Receipts show VAT included in the total.',
                      taxEnabled,
                      (v) => setLocal(() => taxEnabled = v),
                    ),
                    if (taxEnabled) ...[
                      GlassField(controller: tin, label: 'TIN'),
                      GlassField(controller: trn, label: 'TRN (optional)'),
                      GlassField(
                        controller: vatRate,
                        label: 'VAT rate %',
                        keyboardType: TextInputType.number,
                      ),
                    ],
                    _dialogSection('Barcode devices'),
                    switchRow(
                      'Barcode label printer',
                      'Enables Print label in Inventory.',
                      barcodePrinter,
                      (v) => setLocal(() => barcodePrinter = v),
                    ),
                    switchRow(
                      'Barcode scanner',
                      'Scan items into checkout.',
                      barcodeScanner,
                      (v) => setLocal(() => barcodeScanner = v),
                    ),
                    _dialogSection('Optional modules'),
                    switchRow(
                      'Cash drawer',
                      'Float count and cash movements — only when a '
                          'cashier handles money.',
                      cashDrawerEnabled,
                      (v) => setLocal(() => cashDrawerEnabled = v),
                    ),
                    switchRow(
                      'Purchase orders',
                      'Supplier reorder and delivery receiving.',
                      purchaseOrdersEnabled,
                      (v) => setLocal(() => purchaseOrdersEnabled = v),
                    ),
                    _dialogSection('Operation mode'),
                    for (final m in OperationMode.values)
                      RadioListTile<OperationMode>(
                        value: m,
                        groupValue: mode,
                        activeColor: GlassLiquidTheme.accentGreen,
                        title: Text(
                          m.name,
                          style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                        onChanged: (v) {
                          if (v != null) setLocal(() => mode = v);
                        },
                      ),
                    _dialogSection('How you sell'),
                    for (final m in SellingMode.values)
                      RadioListTile<SellingMode>(
                        value: m,
                        groupValue: sellingMode,
                        activeColor: GlassLiquidTheme.accentGreen,
                        title: Text(
                          m.label,
                          style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                        subtitle: Text(
                          m == SellingMode.retail
                              ? 'Unit prices at the till'
                              : m == SellingMode.wholesale
                                  ? 'Pack prices at the till'
                                  : 'Cashier chooses unit or pack',
                          style: GoogleFonts.poppins(
                            color: Colors.white54,
                            fontSize: 11,
                          ),
                        ),
                        onChanged: (v) {
                          if (v != null) setLocal(() => sellingMode = v);
                        },
                      ),
                    _dialogSection('Control center'),
                    for (final c in ControlCenterChoice.values)
                      RadioListTile<ControlCenterChoice>(
                        value: c,
                        groupValue: controlCenter,
                        activeColor: GlassLiquidTheme.accentGreen,
                        title: Text(
                          c.name,
                          style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                        onChanged: (v) {
                          if (v != null) setLocal(() => controlCenter = v);
                        },
                      ),
                    _dialogSection('Website'),
                    switchRow(
                      'Website enabled',
                      'Domain registered / requested via 7VoidLabs.',
                      websiteEnabled,
                      (v) => setLocal(() => websiteEnabled = v),
                    ),
                    if (websiteEnabled)
                      GlassField(
                        controller: websiteDomain,
                        label: 'Domain',
                        hint: 'e.g. myshop.co.ug',
                      ),
                    _dialogSection('Branding'),
                    Text(
                      logoPath.isEmpty
                          ? 'No logo on file'
                          : 'Logo: …/${logoPath.split(RegExp(r'[/\\]')).last}',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 8),
                    GlassDialogButton(
                      label: logoPath.isEmpty ? 'Upload logo' : 'Replace logo',
                      icon: FontAwesomeIcons.upload,
                      onPressed: pickLogo,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      loginImagePath.isEmpty
                          ? 'No login image on file'
                          : 'Login image: …/${loginImagePath.split(RegExp(r'[/\\]')).last}',
                      style: GoogleFonts.poppins(
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                    ),
                    const SizedBox(height: 8),
                    GlassDialogButton(
                      label: loginImagePath.isEmpty
                          ? 'Upload login image'
                          : 'Replace login image',
                      icon: FontAwesomeIcons.upload,
                      onPressed: pickLogin,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      PosConfig.logoSpec,
                      style: GoogleFonts.poppins(
                        fontSize: 11,
                        color: Colors.white.withOpacity(0.45),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              GlassDialogButton(
                label: 'Cancel',
                onPressed: () => Navigator.pop(ctx),
              ),
              GlassDialogButton(
                primary: true,
                label: 'Save overrides',
                icon: FontAwesomeIcons.floppyDisk,
                onPressed: () async {
                  final err = PosConfig.applySetupOverrides(
                    p,
                    companyName: company.text,
                    tagline: tagline.text,
                    addressLine: address.text,
                    phone1: phone1.text,
                    phone2: phone2.text,
                    email: email.text,
                    receiptFooter: footer.text,
                    currency: currency.text,
                    taxEnabled: taxEnabled,
                    vatRateText: vatRate.text,
                    tin: tin.text,
                    trn: trn.text,
                    barcodeLabelPrinter: barcodePrinter,
                    barcodeScanner: barcodeScanner,
                    cashDrawerEnabled: cashDrawerEnabled,
                    purchaseOrdersEnabled: purchaseOrdersEnabled,
                    lowStockText: lowStock.text,
                    branchCode: branchCode.text,
                    branchName: branchName.text,
                    mode: mode,
                    sellingMode: sellingMode,
                    controlCenter: controlCenter,
                    websiteEnabled: websiteEnabled,
                    websiteDomain: websiteDomain.text,
                  );
                  if (err != null) {
                    setLocal(() => formError = err);
                    return;
                  }
                  p.logoPath = logoPath;
                  p.loginImagePath = loginImagePath;
                  await PosConfig.instance.save();
                  await PosDatabase.instance.audit(
                    Session.instance.username,
                    'setup_overrides',
                    p.companyName,
                  );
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

  Widget _dialogSection(String text) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 10),
    child: Text(
      text,
      style: GoogleFonts.poppins(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: Colors.white.withOpacity(0.85),
      ),
    ),
  );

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
                        fontSize: 11, color: Colors.white.withOpacity(0.5)),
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
                      title: const Text('Use SSL (port 465)',
                          style: TextStyle(color: Colors.white)),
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
              fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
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
                      fontSize: 14, color: Colors.white.withOpacity(0.6))),
            ),
            Expanded(
              child: Text(value,
                  style: GoogleFonts.poppins(
                      fontSize: 14,
                      color: Colors.white,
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
        // Create staff till logins here (agri-style): Settings → Staff & Shifts
        // → Register. Not a sidebar tab — configuration, not day-to-day till work.
        if (Session.instance.isManager)
          GlassListCard(
            icon: FontAwesomeIcons.userClock,
            iconColor: GlassLiquidTheme.accentPurple,
            title: 'Staff & Shifts',
            subtitle:
                'Create staff accounts (username + password), view '
                'credentials and login shifts',
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => const StaffShiftsScreen())),
          ),
        GlassPanel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionTitle('Theme'),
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
        if (Session.instance.isManager)
          GlassListCard(
            icon: FontAwesomeIcons.codeBranch,
            iconColor: GlassLiquidTheme.accentPurple,
            title: 'Branch identity',
            subtitle:
                '${profile.branchName} · code ${profile.branchCode} · '
                'id ${profile.branchId}',
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: _branchDialog,
          ),
        if (Session.instance.isManager)
          GlassListCard(
            icon: FontAwesomeIcons.sliders,
            iconColor: GlassLiquidTheme.accentGreen,
            title: 'Installation / setup overrides',
            subtitle:
                'Company, VAT, currency, receipt, branch, branding — '
                'same fields as first-run setup',
            trailing: const Icon(Icons.arrow_forward_ios, size: 16),
            onTap: _setupOverridesDialog,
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
            _infoRow('Selling', profile.sellingMode.label),
            _infoRow(
                'Branch',
                '${profile.branchName} (${profile.branchCode})'),
            _infoRow('Branch id', profile.branchId),
            _infoRow('Barcode printer',
                profile.barcodeLabelPrinter ? 'Yes' : 'No'),
            _infoRow('Barcode scanner', profile.barcodeScanner ? 'Yes' : 'No'),
            _infoRow(
                'Cash drawer', profile.cashDrawerEnabled ? 'On' : 'Off'),
            _infoRow('Purchase orders',
                profile.purchaseOrdersEnabled ? 'On' : 'Off'),
            _infoRow(
                'Low-stock default', '${profile.defaultLowStockThreshold}'),
            _infoRow('Receipt footer', profile.receiptFooter),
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
                    size: 14, color: _hover ? Colors.black : Colors.white),
                const SizedBox(width: 6),
              ],
              Text(
                widget.label,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                  color: _hover ? Colors.black : Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

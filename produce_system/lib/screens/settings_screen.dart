import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/produce_config.dart';
import '../db/produce_database.dart';
import '../models/models.dart';
import 'package:theye_ui/theme.dart';

/// Theme, my credentials, pay-rule editing, and (in manager+staff mode)
/// account management for the manager.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  List<Map<String, dynamic>> _accounts = [];

  bool get _separated =>
      ProduceConfig.instance.profile.staffing == StaffingMode.managerAndStaff;

  Future<void> _load() async {
    if (!_separated || !Session.instance.isManager) return;
    final d = await ProduceDatabase.instance.db;
    final rows = await d.query('accounts', orderBy: 'role DESC, username');
    setState(() => _accounts = rows);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _editAccount({Map<String, dynamic>? existing,
      bool selfOnly = false}) async {
    final username = TextEditingController(
        text: existing?['username'] as String? ??
            (selfOnly ? Session.instance.username : ''));
    final password = TextEditingController(
        text: existing?['password_plain'] as String? ?? '');
    String role = existing?['role'] as String? ?? 'staff';
    var tabs = TabAccess.parse(existing?['tabs'] as String?);
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => GlassDialog(
          icon: selfOnly
              ? FontAwesomeIcons.key
              : (existing == null
                  ? FontAwesomeIcons.userPlus
                  : FontAwesomeIcons.userPen),
          title: selfOnly
              ? 'Change my credentials'
              : (existing == null
                  ? 'Register account'
                  : 'Edit ${existing['username']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            GlassField(
                controller: username, label: 'Username', autofocus: true),
            GlassField(controller: password, label: 'Password'),
            if (!selfOnly && _separated) ...[
              GlassSegmented<String>(
                selected: role,
                onChanged: (v) => setD(() => role = v),
                options: const [
                  ('staff', 'Staff', FontAwesomeIcons.user),
                  ('manager', 'Manager', FontAwesomeIcons.userShield),
                ],
              ),
              // A manager opens everything, so there is nothing to grant.
              if (role == 'staff') ...[
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Can also open',
                    style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: GlassLiquidTheme.textPrimary),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'POE always. Loans stay with managers whatever is ticked.',
                    style: GoogleFonts.poppins(
                        fontSize: 11, color: GlassLiquidTheme.textTertiary),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final (id, label) in TabAccess.grantable)
                    FilterChip(
                      label: Text(label,
                          style: GoogleFonts.poppins(fontSize: 12)),
                      selected: tabs.contains(id),
                      onSelected: (on) => setD(() {
                        if (on) {
                          tabs = {...tabs, id};
                        } else {
                          tabs = {...tabs}..remove(id);
                        }
                      }),
                    ),
                ]),
              ],
            ],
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
                final d = await ProduceDatabase.instance.db;
                if (selfOnly) {
                  await d.update(
                      'accounts',
                      {
                        'username': u,
                        'password_hash': hashPassword(p),
                        'password_plain': p,
                      },
                      where: 'id = ?',
                      whereArgs: [Session.instance.accountId]);
                  Session.instance.username = u;
                } else if (existing == null) {
                  await d.insert('accounts', {
                    'username': u,
                    'password_hash': hashPassword(p),
                    'password_plain': p,
                    'role': role,
                    'tabs': TabAccess.encode(tabs),
                    'active': 1,
                    'created_at': DateTime.now().toIso8601String(),
                  });
                } else {
                  await d.update(
                      'accounts',
                      {
                        'username': u,
                        'password_hash': hashPassword(p),
                        'password_plain': p,
                        'role': role,
                        'tabs': TabAccess.encode(tabs),
                      },
                      where: 'id = ?',
                      whereArgs: [existing['id']]);
                }
                await ProduceDatabase.instance.audit(
                    Session.instance.username, 'account_change', u);
                if (ctx.mounted) Navigator.pop(ctx);
                _load();
                setState(() {});
              },
            ),
          ],
        ),
      ),
    );
  }

  /// What a staff account has been granted beyond POE, for their row in the
  /// accounts list.
  String _grantedLabel(Map<String, dynamic> account) {
    final tabs = TabAccess.parse(account['tabs'] as String?);
    if (tabs.isEmpty) return ' only';
    return ', ${[
      for (final (id, label) in TabAccess.grantable)
        if (tabs.contains(id)) label,
    ].join(', ')}';
  }

  Widget _sectionTitle(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          text,
          style: GoogleFonts.poppins(
              fontSize: 16, fontWeight: FontWeight.w600, color: GlassLiquidTheme.textPrimary),
        ),
      );

  InputDecoration _fieldDecoration(String label) => InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, fontSize: 13),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Colors.white.withOpacity(0.25)),
          borderRadius: BorderRadius.circular(12),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: BorderSide(color: GlassLiquidTheme.accentBlue),
          borderRadius: BorderRadius.circular(12),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final p = ProduceConfig.instance.profile;
    return GlassScreen(
      header: const GlassHeader(icon: Icons.settings, title: 'Settings'),
      child: ListView(children: [
        GlassListCard(
          icon: FontAwesomeIcons.key,
          iconColor: GlassLiquidTheme.accentBlue,
          title: 'Change my username & password',
          subtitle: 'Signed in as ${Session.instance.username}',
          trailing: const Icon(Icons.arrow_forward_ios, size: 16),
          onTap: () => _editAccount(selfOnly: true),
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
          GlassPanel(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _sectionTitle('Worker pay rules'),
              Row(children: [
                Expanded(
                  child: TextFormField(
                    initialValue: p.bagThresholdKg.toStringAsFixed(0),
                    keyboardType: TextInputType.number,
                    style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                    decoration: _fieldDecoration('Threshold (kg)'),
                    onChanged: (v) =>
                        p.bagThresholdKg = double.tryParse(v) ?? 150,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    initialValue: p.payBelowThreshold.toStringAsFixed(0),
                    keyboardType: TextInputType.number,
                    style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                    decoration: _fieldDecoration('Below rate'),
                    onChanged: (v) =>
                        p.payBelowThreshold = double.tryParse(v) ?? 1000,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    initialValue: p.payAtOrAboveThreshold.toStringAsFixed(0),
                    keyboardType: TextInputType.number,
                    style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                    decoration: _fieldDecoration('At/above rate'),
                    onChanged: (v) =>
                        p.payAtOrAboveThreshold = double.tryParse(v) ?? 1500,
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              TextFormField(
                initialValue: p.poeLaborPerBag.toStringAsFixed(0),
                keyboardType: TextInputType.number,
                style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                decoration: _fieldDecoration(
                    'POE labor per bag — flat, deducted from the seller'),
                onChanged: (v) => p.poeLaborPerBag = double.tryParse(v) ?? 1500,
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: GlassActionButton(
                  icon: FontAwesomeIcons.floppyDisk,
                  label: 'Save pay rules',
                  onPressed: () async {
                    await ProduceConfig.instance.save();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Pay rules saved')));
                    }
                  },
                ),
              ),
            ]),
          ),
        if (_separated && Session.instance.isManager) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              Text('Accounts',
                  style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: GlassLiquidTheme.textPrimary)),
              const Spacer(),
              GlassActionButton(
                icon: FontAwesomeIcons.userPlus,
                label: 'Register',
                onPressed: () => _editAccount(),
              ),
            ]),
          ),
          for (final a in _accounts)
            GlassListCard(
              icon: a['role'] == 'manager'
                  ? FontAwesomeIcons.userShield
                  : FontAwesomeIcons.user,
              iconColor: a['role'] == 'manager'
                  ? GlassLiquidTheme.accentPurple
                  : GlassLiquidTheme.accentBlue,
              title: a['username'] as String,
              chips: [
                GlassChip(
                  label: '${a['role']}'.toUpperCase(),
                  color: a['role'] == 'manager'
                      ? GlassLiquidTheme.accentPurple
                      : GlassLiquidTheme.accentBlue,
                ),
              ],
              subtitle: 'Password: ${a['password_plain']}'
                  '${a['role'] == 'manager' ? ' · opens everything' : ' · POE${_grantedLabel(a)}'}',
              trailing: IconButton(
                  icon: const Icon(Icons.key),
                  onPressed: () => _editAccount(existing: a)),
            ),
        ],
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

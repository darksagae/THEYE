import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../theme/glass_liquid_theme.dart';
import '../theme/theme_provider.dart';
import '../widgets/glass_ui.dart';

/// Manager view: register staff, see usernames AND passwords, open a staff
/// member's activity, change credentials, and review login shifts.
/// (Staff can change their own credentials in Settings; the change is logged
/// and the manager can always see the current password here.)
class StaffShiftsScreen extends StatefulWidget {
  const StaffShiftsScreen({super.key});

  @override
  State<StaffShiftsScreen> createState() => _StaffShiftsScreenState();
}

class _StaffShiftsScreenState extends State<StaffShiftsScreen> {
  final _money = NumberFormat('#,##0');
  List<Map<String, dynamic>> _staff = [];
  List<Map<String, dynamic>> _shifts = [];
  // Commission earned per operator this month.
  Map<String, double> _commissionMonth = {};
  String _filter = '';

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final staff = await d.query('staff', orderBy: 'role DESC, username');
    final shifts =
        await d.query('shifts', orderBy: 'login_at DESC', limit: 200);
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month).toIso8601String();
    final comm = await d.rawQuery(
        'SELECT operator, COALESCE(SUM(commission),0) c FROM sales '
        'WHERE at >= ? GROUP BY operator',
        [monthStart]);
    setState(() {
      _staff = staff;
      _shifts = shifts;
      _commissionMonth = {
        for (final r in comm) r['operator'] as String: (r['c'] as num).toDouble()
      };
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _registerOrEdit({Map<String, dynamic>? existing}) async {
    final username =
        TextEditingController(text: existing?['username'] as String? ?? '');
    final password = TextEditingController(
        text: existing?['password_plain'] as String? ?? '');
    final commission = TextEditingController(
        text: (existing?['commission_rate'] ?? 0).toString());
    // New accounts are always staff; an edit preserves whatever role the
    // account already has.
    final role = existing?['role'] as String? ?? 'staff';
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => GlassDialog(
          icon: existing == null
              ? FontAwesomeIcons.userPlus
              : FontAwesomeIcons.userPen,
          title: existing == null
              ? 'Register account'
              : 'Edit ${existing['username']}',
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            GlassField(
                controller: username, label: 'Username', autofocus: true),
            GlassField(controller: password, label: 'Password'),
            GlassField(
                controller: commission,
                label: 'Commission rate (% of sales)',
                keyboardType: TextInputType.number),
            // A manager registers till staff only — manager accounts are
            // created in the control center, so nobody at the counter can
            // grant themselves manager rights. Editing keeps the existing
            // role, so this dialog can never promote or demote.
            if (existing == null)
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text(
                  'Registers a staff till account. Manager accounts are '
                  'created in the control center.',
                  style: TextStyle(fontSize: 11, color: Colors.white54),
                ),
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
                final rate =
                    double.tryParse(commission.text.trim()) ?? 0;
                if (existing == null) {
                  await d.insert('staff', {
                    'username': u,
                    'password_hash': hashPassword(p),
                    'password_plain': p,
                    'role': role,
                    'commission_rate': rate,
                    'active': 1,
                    'created_at': DateTime.now().toIso8601String(),
                  });
                  await PosDatabase.instance.audit(
                      Session.instance.username, 'staff_register', '$u ($role)');
                } else {
                  await d.update(
                      'staff',
                      {
                        'username': u,
                        'password_hash': hashPassword(p),
                        'password_plain': p,
                        'role': role,
                        'commission_rate': rate,
                      },
                      where: 'id = ?',
                      whereArgs: [existing['id']]);
                  await PosDatabase.instance.audit(
                      Session.instance.username, 'staff_edit', u);
                }
                if (ctx.mounted) Navigator.pop(ctx);
                _load();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openActivity(Map<String, dynamic> staff) async {
    final d = await PosDatabase.instance.db;
    final rows = await d.query('audit_log',
        where: 'operator = ?',
        whereArgs: [staff['username']],
        orderBy: 'at DESC',
        limit: 200);
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.clipboardCheck,
        title: 'Activity — ${staff['username']}',
        width: 540,
        content: SizedBox(
          height: 420,
          child: rows.isEmpty
              ? const GlassEmptyState(
                  icon: FontAwesomeIcons.clipboardCheck,
                  title: 'No activity yet',
                )
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final r = rows[i];
                    return GlassListCard(
                      icon: FontAwesomeIcons.clipboardCheck,
                      iconColor: GlassLiquidTheme.accentTeal,
                      title: '${r['action']} — ${r['details']}',
                      subtitle: DateFormat('dd MMM yyyy HH:mm')
                          .format(DateTime.parse(r['at'] as String)),
                    );
                  },
                ),
        ),
        actions: [
          GlassDialogButton(
              label: 'Close', onPressed: () => Navigator.pop(ctx)),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> get _visibleStaff {
    if (_filter.trim().isEmpty) return _staff;
    final q = _filter.toLowerCase();
    return _staff
        .where((s) =>
            '${s['username']}'.toLowerCase().contains(q) ||
            '${s['role']}'.toLowerCase().contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    // Pushed from Settings rather than shown as a tab, so this screen paints
    // its own gradient instead of inheriting the home screen's.
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) => Scaffold(
        body: Container(
          decoration:
              BoxDecoration(gradient: themeProvider.backgroundGradient),
          child: SafeArea(child: _buildBody()),
        ),
      ),
    );
  }

  Widget _buildBody() {
    final staff = _visibleStaff;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.groups,
        title: 'Staff & Shifts',
        pill: '${_staff.length} accounts',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.arrowLeft,
            label: 'Back',
            onPressed: () => Navigator.pop(context),
          ),
          GlassActionButton(
            icon: FontAwesomeIcons.userPlus,
            label: 'Register',
            onPressed: () => _registerOrEdit(),
          ),
        ],
      ),
      search: GlassSearchBar(
        hintText: 'Search staff...',
        onChanged: (v) => setState(() => _filter = v),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Staff accounts
        Expanded(
          child: staff.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FaIcon(
                        FontAwesomeIcons.userGroup,
                        size: 64,
                        color: Colors.white.withOpacity(0.5),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No staff accounts',
                        style: GoogleFonts.poppins(
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                          color: Colors.white.withOpacity(0.8),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Create a till login with username + password',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 14,
                          color: Colors.white.withOpacity(0.6),
                        ),
                      ),
                      const SizedBox(height: 20),
                      GlassActionButton(
                        icon: FontAwesomeIcons.userPlus,
                        label: 'Register staff account',
                        onPressed: () => _registerOrEdit(),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  itemCount: staff.length,
                  itemBuilder: (_, i) {
                    final s = staff[i];
                    final isManager = s['role'] == 'manager';
                    final rate =
                        (s['commission_rate'] as num?)?.toDouble() ?? 0;
                    final earned = _commissionMonth[s['username']] ?? 0;
                    final cur = PosConfig.instance.profile.currency;
                    return GlassListCard(
                      icon: isManager
                          ? FontAwesomeIcons.userShield
                          : FontAwesomeIcons.user,
                      iconColor: isManager
                          ? GlassLiquidTheme.accentPurple
                          : GlassLiquidTheme.accentBlue,
                      title: s['username'] as String,
                      chips: [
                        GlassChip(
                          label: '${s['role']}'.toUpperCase(),
                          color: isManager
                              ? GlassLiquidTheme.accentPurple
                              : GlassLiquidTheme.accentBlue,
                        ),
                        if (rate > 0)
                          GlassChip(
                            label: 'COMM ${_money.format(rate)}%',
                            color: GlassLiquidTheme.accentTeal,
                          ),
                      ],
                      subtitle: earned > 0
                          ? 'Password: ${s['password_plain']} · earned $cur '
                              '${_money.format(earned)} this month'
                          : 'Password: ${s['password_plain']}',
                      trailing:
                          Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                            tooltip: 'Open activity',
                            icon: const Icon(Icons.visibility),
                            onPressed: () => _openActivity(s)),
                        IconButton(
                            tooltip: 'Change credentials',
                            icon: const Icon(Icons.key),
                            onPressed: () => _registerOrEdit(existing: s)),
                      ]),
                    );
                  },
                ),
        ),
        const SizedBox(width: 16),
        // Shifts
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Shifts',
                    style: GoogleFonts.poppins(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
                const SizedBox(height: 12),
                Expanded(
                  child: _shifts.isEmpty
                      ? const GlassEmptyState(
                          icon: FontAwesomeIcons.userClock,
                          title: 'No shifts yet',
                        )
                      : ListView.builder(
                          itemCount: _shifts.length,
                          itemBuilder: (_, i) {
                            final sh = _shifts[i];
                            final login =
                                DateTime.parse(sh['login_at'] as String);
                            final logout = sh['logout_at'] == null
                                ? null
                                : DateTime.parse(sh['logout_at'] as String);
                            final onShift = logout == null;
                            return GlassListCard(
                              icon: onShift
                                  ? FontAwesomeIcons.circlePlay
                                  : FontAwesomeIcons.circleStop,
                              iconColor: onShift
                                  ? GlassLiquidTheme.accentGreen
                                  : GlassLiquidTheme.accentBlue,
                              title: sh['username'] as String,
                              chips: [
                                if (onShift)
                                  const GlassChip(
                                      label: 'ON SHIFT',
                                      color: GlassLiquidTheme.accentGreen),
                              ],
                              subtitle:
                                  '${DateFormat('dd MMM HH:mm').format(login)}'
                                  '${onShift ? '' : ' → ${DateFormat('HH:mm').format(logout)}'}',
                            );
                          },
                        ),
                ),
              ]),
        ),
      ]),
    );
  }
}

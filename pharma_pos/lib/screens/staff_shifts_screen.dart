import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../db/pos_database.dart';
import '../models/models.dart';
import '../theme/glass_liquid_theme.dart';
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
  List<Map<String, dynamic>> _staff = [];
  List<Map<String, dynamic>> _shifts = [];
  String _filter = '';

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final staff = await d.query('staff', orderBy: 'role DESC, username');
    final shifts =
        await d.query('shifts', orderBy: 'login_at DESC', limit: 200);
    setState(() {
      _staff = staff;
      _shifts = shifts;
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
    String role = existing?['role'] as String? ?? 'staff';
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null
              ? 'Register account'
              : 'Edit ${existing['username']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: username,
                decoration: const InputDecoration(labelText: 'Username')),
            TextField(
                controller: password,
                decoration: const InputDecoration(labelText: 'Password')),
            const SizedBox(height: 10),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'staff', label: Text('Staff')),
                ButtonSegment(value: 'manager', label: Text('Manager')),
              ],
              selected: {role},
              onSelectionChanged: (s) => setD(() => role = s.first),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final u = username.text.trim();
                final p = password.text;
                if (u.isEmpty || p.isEmpty) return;
                final d = await PosDatabase.instance.db;
                if (existing == null) {
                  await d.insert('staff', {
                    'username': u,
                    'password_hash': hashPassword(p),
                    'password_plain': p,
                    'role': role,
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
                      },
                      where: 'id = ?',
                      whereArgs: [existing['id']]);
                  await PosDatabase.instance.audit(
                      Session.instance.username, 'staff_edit', u);
                }
                if (ctx.mounted) Navigator.pop(ctx);
                _load();
              },
              child: const Text('Save'),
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
      builder: (ctx) => AlertDialog(
        title: Text('Activity — ${staff['username']}'),
        content: SizedBox(
          width: 480,
          height: 420,
          child: rows.isEmpty
              ? const Center(child: Text('No activity yet'))
              : ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final r = rows[i];
                    return ListTile(
                      dense: true,
                      title: Text('${r['action']} — ${r['details']}'),
                      subtitle: Text(DateFormat('dd MMM yyyy HH:mm')
                          .format(DateTime.parse(r['at'] as String))),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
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
    final staff = _visibleStaff;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.groups,
        title: 'Staff & Shifts',
        pill: '${_staff.length} accounts',
        actions: [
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
              ? const GlassEmptyState(
                  icon: FontAwesomeIcons.userGroup,
                  title: 'No staff accounts',
                  subtitle: 'Register an account to give someone a login',
                )
              : ListView.builder(
                  itemCount: staff.length,
                  itemBuilder: (_, i) {
                    final s = staff[i];
                    final isManager = s['role'] == 'manager';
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
                      ],
                      subtitle: 'Password: ${s['password_plain']}',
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

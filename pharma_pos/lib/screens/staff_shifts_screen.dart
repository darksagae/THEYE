import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/pos_database.dart';
import '../models/models.dart';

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

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Staff accounts
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Text('Accounts',
                      style: TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  const Spacer(),
                  FilledButton.icon(
                      onPressed: () => _registerOrEdit(),
                      icon: const Icon(Icons.person_add),
                      label: const Text('Register')),
                ]),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    itemCount: _staff.length,
                    itemBuilder: (_, i) {
                      final s = _staff[i];
                      return Card(
                        child: ListTile(
                          leading: Icon(s['role'] == 'manager'
                              ? Icons.admin_panel_settings
                              : Icons.person),
                          title: Text('${s['username']} (${s['role']})'),
                          subtitle:
                              Text('Password: ${s['password_plain']}'),
                          trailing:
                              Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                                tooltip: 'Open activity',
                                icon: const Icon(Icons.visibility),
                                onPressed: () => _openActivity(s)),
                            IconButton(
                                tooltip: 'Change credentials',
                                icon: const Icon(Icons.key),
                                onPressed: () =>
                                    _registerOrEdit(existing: s)),
                          ]),
                        ),
                      );
                    },
                  ),
                ),
              ]),
        ),
        const SizedBox(width: 16),
        // Shifts
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Shifts',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    itemCount: _shifts.length,
                    itemBuilder: (_, i) {
                      final sh = _shifts[i];
                      final login = DateTime.parse(sh['login_at'] as String);
                      final logout = sh['logout_at'] == null
                          ? null
                          : DateTime.parse(sh['logout_at'] as String);
                      return ListTile(
                        dense: true,
                        leading: Icon(
                            logout == null
                                ? Icons.play_circle
                                : Icons.stop_circle,
                            color: logout == null
                                ? Colors.greenAccent
                                : Colors.white38),
                        title: Text(sh['username'] as String),
                        subtitle: Text(
                            '${DateFormat('dd MMM HH:mm').format(login)}'
                            '${logout == null ? ' — on shift' : ' → ${DateFormat('HH:mm').format(logout)}'}'),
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

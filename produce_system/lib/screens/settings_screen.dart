import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/produce_config.dart';
import '../db/produce_database.dart';
import '../models/models.dart';
import '../theme/theme_provider.dart';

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
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(selfOnly
              ? 'Change my credentials'
              : (existing == null
                  ? 'Register account'
                  : 'Edit ${existing['username']}')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
                controller: username,
                decoration: const InputDecoration(labelText: 'Username')),
            TextField(
                controller: password,
                decoration: const InputDecoration(labelText: 'Password')),
            if (!selfOnly && _separated) ...[
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'staff', label: Text('Staff')),
                  ButtonSegment(value: 'manager', label: Text('Manager')),
                ],
                selected: {role},
                onSelectionChanged: (s) => setD(() => role = s.first),
              ),
            ],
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
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final p = ProduceConfig.instance.profile;
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Settings',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Theme',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final name in theme.availableThemes)
                ChoiceChip(
                  label: Text(name.replaceAll('_', ' ')),
                  selected: theme.currentTheme == name,
                  onSelected: (_) => theme.setTheme(name),
                ),
            ]),
          ]),
        ),
      ),
      Card(
        child: ListTile(
          leading: const Icon(Icons.key),
          title: const Text('Change my username & password'),
          subtitle: Text('Signed in as ${Session.instance.username}'),
          onTap: () => _editAccount(selfOnly: true),
        ),
      ),
      if (Session.instance.isManager)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Worker pay rules',
                  style:
                      TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: TextFormField(
                    initialValue: p.bagThresholdKg.toStringAsFixed(0),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Threshold (kg)',
                        border: OutlineInputBorder()),
                    onChanged: (v) =>
                        p.bagThresholdKg = double.tryParse(v) ?? 150,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    initialValue: p.payBelowThreshold.toStringAsFixed(0),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Below rate',
                        border: OutlineInputBorder()),
                    onChanged: (v) =>
                        p.payBelowThreshold = double.tryParse(v) ?? 1000,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    initialValue:
                        p.payAtOrAboveThreshold.toStringAsFixed(0),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'At/above rate',
                        border: OutlineInputBorder()),
                    onChanged: (v) =>
                        p.payAtOrAboveThreshold = double.tryParse(v) ?? 1500,
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                    onPressed: () async {
                      await ProduceConfig.instance.save();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Pay rules saved')));
                      }
                    },
                    child: const Text('Save pay rules')),
              ),
            ]),
          ),
        ),
      if (_separated && Session.instance.isManager)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Text('Accounts',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                const Spacer(),
                FilledButton.icon(
                    onPressed: () => _editAccount(),
                    icon: const Icon(Icons.person_add),
                    label: const Text('Register')),
              ]),
              for (final a in _accounts)
                ListTile(
                  dense: true,
                  leading: Icon(a['role'] == 'manager'
                      ? Icons.admin_panel_settings
                      : Icons.person),
                  title: Text('${a['username']} (${a['role']})'),
                  subtitle: Text('Password: ${a['password_plain']}'),
                  trailing: IconButton(
                      icon: const Icon(Icons.key),
                      onPressed: () => _editAccount(existing: a)),
                ),
            ]),
          ),
        ),
    ]);
  }
}

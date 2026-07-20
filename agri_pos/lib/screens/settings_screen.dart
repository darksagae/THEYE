import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../theme/theme_provider.dart';

/// Settings = theme (the one thing shared with the Car Sales frame) +
/// change my credentials + company profile basics.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _changeMyCredentials() async {
    final s = Session.instance;
    final username = TextEditingController(text: s.username);
    final password = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Change my username & password'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: username,
              decoration: const InputDecoration(labelText: 'New username')),
          TextField(
              controller: password,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New password')),
          const SizedBox(height: 8),
          const Text(
            'Note: the manager can always view current staff credentials '
            'under Staff Shifts.',
            style: TextStyle(fontSize: 11, color: Colors.white54),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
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
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final profile = PosConfig.instance.profile;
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
          onTap: _changeMyCredentials,
        ),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Company profile',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('Company: ${profile.companyName}'),
            Text('Mode: ${profile.mode.name}'),
            Text(
                'Barcode printer: ${profile.barcodeLabelPrinter ? 'Yes' : 'No'} · Scanner: ${profile.barcodeScanner ? 'Yes' : 'No'}'),
            Text('Receipt footer: ${profile.receiptFooter}'),
            const SizedBox(height: 6),
            const Text(
              'Re-run details are editable by 7VoidLabs support; barcode '
              'answers can be flipped here in a future update.',
              style: TextStyle(fontSize: 11, color: Colors.white54),
            ),
          ]),
        ),
      ),
    ]);
  }
}

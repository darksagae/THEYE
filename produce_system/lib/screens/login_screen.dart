import 'package:flutter/material.dart';

import '../config/produce_config.dart';
import '../db/produce_database.dart';
import '../models/models.dart';
import 'home_screen.dart';

/// In "owner only" staffing mode there is a single manager account; in
/// "manager + staff" mode the account type is selected before signing in.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  String _role = 'manager';
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  bool get _separated =>
      ProduceConfig.instance.profile.staffing == StaffingMode.managerAndStaff;

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final d = await ProduceDatabase.instance.db;
      final role = _separated ? _role : 'manager';
      final rows = await d.query('accounts',
          where: 'username = ? AND role = ? AND active = 1',
          whereArgs: [_username.text.trim(), role]);
      if (rows.isEmpty ||
          rows.first['password_hash'] != hashPassword(_password.text)) {
        setState(() => _error = 'Wrong username or password');
        return;
      }
      final s = Session.instance;
      s.accountId = rows.first['id'] as int;
      s.username = rows.first['username'] as String;
      s.role = rows.first['role'] as String;
      await ProduceDatabase.instance.audit(s.username, 'login');
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen()));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final company = ProduceConfig.instance.profile.companyName;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Card(
            margin: const EdgeInsets.all(24),
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(company.isEmpty ? 'Produce System' : company,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 20),
                  if (_separated) ...[
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(
                            value: 'staff',
                            label: Text('Staff'),
                            icon: Icon(Icons.scale)),
                        ButtonSegment(
                            value: 'manager',
                            label: Text('Manager'),
                            icon: Icon(Icons.admin_panel_settings)),
                      ],
                      selected: {_role},
                      onSelectionChanged: (s) =>
                          setState(() => _role = s.first),
                    ),
                    const SizedBox(height: 20),
                  ],
                  TextField(
                      controller: _username,
                      decoration: const InputDecoration(
                          labelText: 'Username',
                          border: OutlineInputBorder())),
                  const SizedBox(height: 14),
                  TextField(
                      controller: _password,
                      obscureText: true,
                      onSubmitted: (_) => _login(),
                      decoration: const InputDecoration(
                          labelText: 'Password',
                          border: OutlineInputBorder())),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!,
                        style: const TextStyle(
                            color: Colors.redAccent, fontSize: 12)),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                      onPressed: _busy ? null : _login,
                      child: Text(_busy ? 'Signing in…' : 'Sign in')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

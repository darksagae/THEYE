import 'package:flutter/material.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import 'home_screen.dart';

/// One login screen with an account-type selector: Staff or Manager.
/// Staff get the lean POS tabs; managers get the full set.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  String _role = 'staff';
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final d = await PosDatabase.instance.db;
      final rows = await d.query('staff',
          where: 'username = ? AND role = ? AND active = 1',
          whereArgs: [_username.text.trim(), _role]);
      if (rows.isEmpty ||
          rows.first['password_hash'] != hashPassword(_password.text)) {
        setState(() => _error = 'Wrong username or password for $_role account');
        return;
      }
      final s = Session.instance;
      s.staffId = rows.first['id'] as int;
      s.username = rows.first['username'] as String;
      s.role = rows.first['role'] as String;
      s.shiftId = await d.insert('shifts', {
        'staff_id': s.staffId,
        'username': s.username,
        'login_at': DateTime.now().toIso8601String(),
      });
      await PosDatabase.instance.audit(s.username, 'login', 'role=${s.role}');
      if (!mounted) return;
      Navigator.of(context)
          .pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final company = PosConfig.instance.profile.companyName;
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
                  Text(company.isEmpty ? 'Agri POS' : company,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  const Text('Sign in to the POS',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white54, fontSize: 12)),
                  const SizedBox(height: 20),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                          value: 'staff',
                          label: Text('Staff account'),
                          icon: Icon(Icons.point_of_sale)),
                      ButtonSegment(
                          value: 'manager',
                          label: Text('Manager account'),
                          icon: Icon(Icons.admin_panel_settings)),
                    ],
                    selected: {_role},
                    onSelectionChanged: (s) =>
                        setState(() => _role = s.first),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _username,
                    decoration: const InputDecoration(
                        labelText: 'Username',
                        border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _password,
                    obscureText: true,
                    onSubmitted: (_) => _login(),
                    decoration: const InputDecoration(
                        labelText: 'Password',
                        border: OutlineInputBorder()),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(_error!,
                        style: const TextStyle(
                            color: Colors.redAccent, fontSize: 12)),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _busy ? null : _login,
                    child: Text(_busy ? 'Signing in…' : 'Sign in'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

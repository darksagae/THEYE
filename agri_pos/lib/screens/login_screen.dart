import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import 'home_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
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
          where: 'username = ? AND active = 1',
          whereArgs: [_username.text.trim()]);

      if (rows.isEmpty) {
        setState(() => _error = 'Username not found');
        return;
      }

      final row = rows.first;
      final storedPw = row['password_plain'] as String?;
      final hash = row['password_hash'] as String?;
      final inputPw = _password.text;

      bool pwMatch = (storedPw != null && storedPw == inputPw) ||
          (hash != null && inputPw == hash);

      if (!pwMatch) {
        setState(() => _error = 'Wrong password');
        return;
      }

      final s = Session.instance;
      s.staffId = row['id'] as int;
      s.username = row['username'] as String;
      s.role = row['role'] as String;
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

  Future<Uint8List?> _getCompanyLogo() async {
    try {
      return await PosConfig.instance.logoBytes();
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _getLoginImage() async {
    try {
      return await PosConfig.instance.loginImageBytes();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width > 900;
    final company = PosConfig.instance.profile.companyName;

    if (!wide) {
      return Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 20),
                FutureBuilder<Uint8List?>(
                  future: _getCompanyLogo(),
                  builder: (_, snap) {
                    if (snap.hasData && snap.data != null) {
                      return Image.memory(snap.data!, height: 120, fit: BoxFit.contain);
                    }
                    return SizedBox(
                      height: 120,
                      child: Center(
                        child: Text(company.isEmpty ? 'Agri POS' : company,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 24, fontWeight: FontWeight.bold)),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 32),
                _buildForm(company),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: Row(
        children: [
          Expanded(
            flex: 1,
            child: FutureBuilder<Uint8List?>(
              future: _getLoginImage(),
              builder: (_, snap) {
                if (snap.hasData && snap.data != null) {
                  return Image.memory(snap.data!,
                      fit: BoxFit.cover, width: double.infinity, height: double.infinity);
                }
                return Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        const Color(0xFF0A0A0A),
                        const Color(0xFF1A0A1A),
                        const Color(0xFF0A0A2A),
                      ],
                    ),
                  ),
                  child: Icon(Icons.image,
                      size: 150, color: Colors.white.withOpacity(0.3)),
                );
              },
            ),
          ),
          Expanded(
            flex: 1,
            child: Container(
              color: const Color(0xFF0E1116),
              padding: const EdgeInsets.all(60),
              child: Center(child: _buildForm(company)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildForm(String company) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder<Uint8List?>(
            future: _getCompanyLogo(),
            builder: (_, snap) {
              if (snap.hasData && snap.data != null) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: Image.memory(snap.data!,
                      height: 100, fit: BoxFit.contain),
                );
              }
              return const SizedBox(height: 20);
            },
          ),
          Text(company.isEmpty ? 'Agri POS' : company,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Text('Sign in',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white54, fontSize: 12)),
          const SizedBox(height: 24),
          TextField(
            controller: _username,
            decoration: InputDecoration(
              labelText: 'Username',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            obscureText: _obscure,
            onSubmitted: (_) => _login(),
            decoration: InputDecoration(
              labelText: 'Password',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
              suffixIcon: IconButton(
                icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12)),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy ? null : _login,
            child: Text(_busy ? 'Signing in…' : 'Sign in'),
          ),
        ],
      ),
    );
  }
}

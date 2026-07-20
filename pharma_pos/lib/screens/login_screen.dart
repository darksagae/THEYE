import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_container.dart';
import 'home_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final db = await PosDatabase.instance.db;
      final staff = await db.query('staff',
          where: 'username = ? AND active = 1',
          whereArgs: [_usernameCtrl.text.trim()]);

      if (staff.isEmpty) {
        setState(() => _error = 'Username not found');
        return;
      }

      final row = staff.first;
      final storedPw = row['password_plain'] as String?;
      final hash = row['password_hash'] as String?;
      final inputPw = _passwordCtrl.text;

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

      await db.insert('shifts',
          {'staff_id': s.staffId, 'username': s.username, 'login_at': DateTime.now().toIso8601String()});

      await db.insert('audit_log', {
        'at': DateTime.now().toIso8601String(),
        'operator': s.username,
        'action': 'login',
        'details': 'Staff login'
      });

      if (!mounted) return;
      Navigator.of(context)
          .pushReplacement(MaterialPageRoute(builder: (_) => const HomeScreen()));
    } catch (e) {
      setState(() => _error = '$e');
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
                            style: GlassLiquidTheme.heading1),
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
      body: Stack(
        children: [
          Row(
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
                  color: const Color(0xFF0A0A0A),
                  padding: const EdgeInsets.all(60),
                  child: Center(child: _buildForm(company)),
                ),
              ),
            ],
          ),
          Positioned(
            top: 0,
            right: 0,
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.remove, color: Colors.white54),
                  onPressed: () => windowManager.minimize(),
                  tooltip: 'Minimize',
                ),
                IconButton(
                  icon: const Icon(Icons.unfold_less, color: Colors.white54),
                  onPressed: () => windowManager.maximize(),
                  tooltip: 'Maximize',
                ),
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white54),
                  onPressed: () => windowManager.close(),
                  tooltip: 'Close',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildForm(String company) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 450),
      child: GlassContainer(
        padding: const EdgeInsets.all(GlassLiquidTheme.spacingXXLarge),
        borderRadius: GlassLiquidTheme.radiusXXLarge,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FutureBuilder<Uint8List?>(
              future: _getCompanyLogo(),
              builder: (_, snap) {
                if (snap.hasData && snap.data != null) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: GlassLiquidTheme.spacingLarge),
                    child: Center(
                      child: SizedBox(
                        width: 140,
                        height: 80,
                        child: Image.memory(snap.data!, fit: BoxFit.contain),
                      ),
                    ),
                  );
                }
                return const SizedBox(height: GlassLiquidTheme.spacingLarge);
              },
            ),
            Text(
              'Welcome Back',
              style: GlassLiquidTheme.heading1.copyWith(fontSize: 32, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            Text(
              'Sign in to continue to ${company.isEmpty ? "Agri POS" : company}',
              style: GlassLiquidTheme.bodyLarge.copyWith(
                color: GlassLiquidTheme.textSecondary,
              ),
            ),
            const SizedBox(height: GlassLiquidTheme.spacingXXLarge),
            GlassInputField(
              controller: _usernameCtrl,
              hintText: 'Enter your username',
              prefixIcon: const Icon(Icons.person, size: 16),
            ),
            const SizedBox(height: GlassLiquidTheme.spacingLarge),
            GlassInputField(
              controller: _passwordCtrl,
              hintText: 'Enter your password',
              obscureText: _obscure,
              prefixIcon: const Icon(Icons.lock, size: 16),
              suffixIcon: IconButton(
                icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Contact support@7void.uk to reset your password'),
                      duration: Duration(seconds: 4),
                    ),
                  );
                },
                child: Text(
                  'Forgot password?',
                  style: GlassLiquidTheme.bodySmall.copyWith(
                    color: GlassLiquidTheme.accentBlue,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Text(_error!,
                  style: GlassLiquidTheme.bodySmall.copyWith(
                    color: GlassLiquidTheme.accentRed,
                  )),
            ],
            const SizedBox(height: GlassLiquidTheme.spacingXLarge),
            GlassButton(
              onPressed: _busy ? null : _login,
              isLoading: _busy,
              child: Text(
                _busy ? 'Signing in…' : 'Sign in',
                style: GlassLiquidTheme.bodyLarge.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

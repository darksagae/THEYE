import 'package:flutter/material.dart';

import '../services/cloud_api.dart';

import '../config/app_branding.dart';
import '../theme/leon_theme.dart';
import '../widgets/leon/leon_bezel_card.dart';
import '../widgets/leon/leon_section_header.dart';
import 'home_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _server = TextEditingController(text: AppBranding.serverUrl);
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  /// Signs in against the company's portal.
  ///
  /// This screen used to ask for the Neon connection string and open the
  /// client's database straight from the phone. It now asks for the portal
  /// address and the manager account — the same three fields the other three
  /// control apps have always used — so the phone never holds a database
  /// credential at all.
  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    await AppBranding.save(url: _server.text.trim());
    final (ok, message) =
        await CloudApi.instance.login(_username.text.trim(), _password.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen()));
    } else {
      setState(() => _error = message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: LeonBezelCard(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      gradient: leonHeroGradient,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.point_of_sale_rounded,
                        color: Colors.white, size: 26),
                  ),
                  const SizedBox(height: 18),
                  Text(AppBranding.companyName,
                      style: LeonTypography.heading(fontSize: 22)),
                  const SizedBox(height: 2),
                  Text('Control Center — connect to your data',
                      style: LeonTypography.sans(
                          fontSize: 12, color: LeonColors.secondary)),
                  const SizedBox(height: 22),
                  const LeonSectionHeader('Company'),
                  const SizedBox(height: 8),
                  TextField(
                      controller: _server,
                      decoration: const InputDecoration(
                          labelText: 'Cloud portal URL',
                          hintText: 'https://yourcompany.7void.uk')),
                  const SizedBox(height: 14),
                  const LeonSectionHeader('Sign in'),
                  const SizedBox(height: 8),
                  TextField(
                      controller: _username,
                      decoration: const InputDecoration(
                          labelText: 'Manager username')),
                  const SizedBox(height: 10),
                  TextField(
                      controller: _password,
                      obscureText: true,
                      onSubmitted: (_) => _connect(),
                      decoration: const InputDecoration(labelText: 'Password')),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!,
                        style: LeonTypography.sans(
                            color: const Color(0xFFDC2626), fontSize: 12)),
                  ],
                  const SizedBox(height: 20),
                  ElevatedButton(
                      onPressed: _busy ? null : _connect,
                      child: Text(_busy ? 'Connecting…' : 'Connect')),
                  const SizedBox(height: 12),
                  Text(
                    // This used to read "copy the connection URL from the
                    // main app". That instruction outlived the thing it
                    // described: the app was moved off direct Postgres, the
                    // connection string it told people to hunt for no longer
                    // exists, and the one string anybody actually reads was
                    // the one the migration missed.
                    'Sign in with the manager account from the cloud portal — '
                    'not the till\'s own staff list. Your records are read '
                    'through the portal, so this app never holds a database '
                    'password.',
                    textAlign: TextAlign.center,
                    style: LeonTypography.sans(
                        fontSize: 10, color: LeonColors.muted),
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

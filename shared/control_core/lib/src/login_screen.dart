import 'package:flutter/material.dart';

import 'app_branding.dart';
import 'cloud_api.dart';

/// Manager sign-in, shared by every control app.
///
/// The screen it opens on success is the one thing that differs between the
/// twelve, so it arrives as a builder rather than an import. That is the whole
/// reason this file could move here: everything else about signing in — the
/// portal address, the account, the three fields and their errors — is the
/// same question in a pharmacy, a school and a produce yard.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.home, this.product = ''});

  /// The product's own first screen, built after a successful sign-in.
  final WidgetBuilder home;

  /// Which of the twelve this is — "Pharmacy", "School", "Produce".
  ///
  /// Twelve control apps otherwise present the same card reading "My Company
  /// — Control Center", and an owner running two THEYE products cannot tell
  /// from it which one they have opened. The company is who; this is what.
  final String product;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _server = TextEditingController(text: AppBranding.serverUrl);
  final _username = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    await AppBranding.save(url: _server.text.trim());
    final (ok, msg) =
        await CloudApi.instance.login(_username.text.trim(), _password.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.of(context)
          .pushReplacement(MaterialPageRoute(builder: widget.home));
    } else {
      setState(() => _error = msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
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
                    Text(AppBranding.companyName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 22, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text(
                        widget.product.isEmpty
                            ? 'Control Center — manager sign in'
                            : '${widget.product} Control Center — manager sign in',
                        textAlign: TextAlign.center,
                        style:
                            TextStyle(color: Colors.white54, fontSize: 12)),
                    const SizedBox(height: 20),
                    TextField(
                        controller: _server,
                        decoration: const InputDecoration(
                            labelText: 'Cloud portal URL',
                            border: OutlineInputBorder())),
                    const SizedBox(height: 14),
                    TextField(
                        controller: _username,
                        decoration: const InputDecoration(
                            labelText: 'Manager username',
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
                        child: Text(_busy ? 'Connecting…' : 'Sign in')),
                    const SizedBox(height: 10),
                    const Text(
                      'Requires online or offline+online mode in the main '
                      'system. 7VoidLabs provisions your private cloud portal.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 10, color: Colors.white38),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

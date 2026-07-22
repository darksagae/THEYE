import 'package:flutter/material.dart';

import '../config/app_branding.dart';
import '../services/neon_api.dart';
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
  final _neon = TextEditingController(text: AppBranding.neonUrl);
  final _name = TextEditingController(text: AppBranding.companyName);
  bool _busy = false;
  String? _error;

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    await AppBranding.save(
        neon: _neon.text.trim(),
        name: _name.text.trim().isEmpty ? null : _name.text.trim());
    final err = await NeonApi.instance.test();
    if (!mounted) return;
    setState(() => _busy = false);
    if (err == null) {
      Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen()));
    } else {
      setState(() => _error = err);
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
                      controller: _name,
                      decoration:
                          const InputDecoration(labelText: 'Company name')),
                  const SizedBox(height: 14),
                  const LeonSectionHeader('Neon database'),
                  const SizedBox(height: 8),
                  TextField(
                      controller: _neon,
                      minLines: 1,
                      maxLines: 3,
                      onSubmitted: (_) => _connect(),
                      decoration: const InputDecoration(
                          labelText: 'Neon connection URL',
                          hintText:
                              'postgresql://user:pass@ep-xxx.neon.tech/neondb')),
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
                    'Reads your live till data directly from your private Neon '
                    'database. Copy the connection URL from the main app: '
                    'Settings → Cloud sync.',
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

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:theye_ui/theye_ui.dart';

import 'pos_config.dart';
import 'pos_core_schema.dart';
import 'session.dart';

/// Sign-in for a THEYE till.
///
/// Shared because it is genuinely the same everywhere: check the username and
/// hashed password against `staff`, open a shift, populate [Session], and go.
/// The product supplies its own database, its own password salt, and what to
/// show once the person is in.
class PosLoginScreen extends StatefulWidget {
  const PosLoginScreen({
    super.key,
    required this.database,
    required this.productSalt,
    required this.subtitle,
    required this.onSignedIn,
  });

  final Future<Database> Function() database;

  /// Must match the salt used when the staff row was written, or every login
  /// fails with "wrong password" and nothing explains why.
  final String productSalt;

  /// Shown under the company name, e.g. 'School Management'.
  final String subtitle;

  /// Builds what to show after a successful sign-in.
  final WidgetBuilder onSignedIn;

  @override
  State<PosLoginScreen> createState() => _PosLoginScreenState();
}

class _PosLoginScreenState extends State<PosLoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();

  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = 'Enter your username and password');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    final d = await widget.database();
    final rows = await d.query(
      'staff',
      where: 'username = ? AND password_hash = ? AND active = 1',
      whereArgs: [
        username,
        PosCoreSchema.hashPassword(widget.productSalt, password),
      ],
      limit: 1,
    );

    if (rows.isEmpty) {
      if (mounted) {
        setState(() {
          _busy = false;
          // Deliberately does not say which of the two was wrong.
          _error = 'Those details do not match an active account';
        });
      }
      return;
    }

    final row = rows.first;
    final session = Session.instance
      ..staffId = row['id'] as int
      ..username = row['username'] as String
      ..role = row['role'] as String
      ..commissionRate = ((row['commission_rate'] ?? 0) as num).toDouble();

    // A shift row per sign-in is what the drawer reconciliation and the
    // per-operator figures are grouped by.
    session.shiftId = await d.insert('shifts', {
      'staff_id': session.staffId,
      'username': session.username,
      'login_at': DateTime.now().toIso8601String(),
    });

    await PosCoreSchema.audit(
      d,
      operator: session.username,
      action: 'sign-in',
    );

    if (!mounted) return;
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute<void>(builder: widget.onSignedIn));
  }

  @override
  Widget build(BuildContext context) {
    final profile = PosConfig.instance.profile;

    return Scaffold(
      backgroundColor: GlassLiquidTheme.currentBackground,
      body: Container(
        decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(GlassLiquidTheme.spacingXLarge),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: GlassCard(
                  padding: const EdgeInsets.all(GlassLiquidTheme.spacingXLarge),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: CompanyLogo(
                          loadBytes: PosConfig.instance.logoBytes,
                          initials: profile.initials,
                          fallbackIcon: Icons.storefront_rounded,
                          width: 64,
                          height: 64,
                        ),
                      ),
                      const SizedBox(height: GlassLiquidTheme.spacingMedium),
                      Text(
                        profile.companyName.isEmpty
                            ? 'THEYE'
                            : profile.companyName,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: GlassLiquidTheme.textPrimary,
                        ),
                      ),
                      Text(
                        widget.subtitle,
                        textAlign: TextAlign.center,
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: GlassLiquidTheme.textTertiary,
                        ),
                      ),
                      const SizedBox(height: GlassLiquidTheme.spacingXLarge),
                      GlassInputField(
                        controller: _username,
                        labelText: 'Username',
                        hintText: 'manager',
                      ),
                      const SizedBox(height: GlassLiquidTheme.spacingMedium),
                      GlassInputField(
                        controller: _password,
                        labelText: 'Password',
                        obscureText: true,
                        onChanged: (_) {},
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: GlassLiquidTheme.spacingMedium),
                        Text(
                          _error!,
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            color: GlassLiquidTheme.error,
                          ),
                        ),
                      ],
                      const SizedBox(height: GlassLiquidTheme.spacingLarge),
                      GlassButton(
                        onPressed: _busy ? null : _signIn,
                        isLoading: _busy,
                        child: const Text('Sign in'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

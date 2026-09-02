import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:theye_ui/theye_ui.dart';

import 'guest_session.dart';
import 'guest_sheet.dart';
import 'pos_config.dart';
import 'pos_core_schema.dart';
import 'session.dart';
import 'support.dart';

/// Sign-in for a THEYE till.
///
/// Shared because it is genuinely the same everywhere: check the username and
/// hashed password against `staff`, open a shift, populate [Session], and go.
/// The product supplies its own database, its own password salt, and what to
/// show once the person is in.
///
/// The split layout — the company's own picture on the left, the sign-in card
/// on the right — matches what the original four products shipped with. A
/// product that has not set a login image gets a themed gradient and an icon
/// instead of a hole, never another company's artwork.
class PosLoginScreen extends StatefulWidget {
  const PosLoginScreen({
    super.key,
    required this.database,
    required this.productSalt,
    required this.subtitle,
    required this.onSignedIn,
    this.fallbackIcon = Icons.storefront_rounded,
  });

  final Future<Database> Function() database;

  /// Must match the salt used when the staff row was written, or every login
  /// fails with "wrong password" and nothing explains why.
  final String productSalt;

  /// Shown under the company name, e.g. 'School Management'.
  final String subtitle;

  /// Builds what to show after a successful sign-in.
  final WidgetBuilder onSignedIn;

  /// Drawn on the left panel when no login image has been uploaded.
  final IconData fallbackIcon;

  @override
  State<PosLoginScreen> createState() => _PosLoginScreenState();
}

class _PosLoginScreenState extends State<PosLoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();

  String _role = 'staff';
  bool _obscure = true;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Signs in somebody who is not on this machine's staff list.
  ///
  /// The whole product then runs against a scratch database in temp, seeded
  /// from the visitor's own cloud records — `TheyeStorage.databaseFile()`
  /// returns the scratch path while a guest is active, so `widget.database`
  /// opens it without knowing anything about guests.
  Future<void> _signInAsVisitor() async {
    final ok = await showGuestSignIn(
      context,
      product: widget.productSalt,
      portalUrl: PosConfig.instance.profile.portalUrl,
      openScratch: widget.database,
    );
    if (!ok || !mounted) return;
    // A visitor is `staff`, never `manager`. Their own shop may have made
    // them one, but a manager's screens at this counter show this counter's
    // settings — and a guest has no business in them.
    //
    // `staffId` is -1 rather than a real row: they are not in this machine's
    // staff table and must not be added to it, and `isLoggedIn` reads the id
    // rather than the name.
    Session.instance
      ..staffId = -1
      ..username = GuestSession.username ?? 'visitor'
      ..role = 'staff'
      ..commissionRate = 0;
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: widget.onSignedIn));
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
      where: 'username = ? AND role = ? AND active = 1',
      whereArgs: [username, _role],
      limit: 1,
    );

    if (rows.isEmpty) {
      // The username might exist under the other role — say so rather than
      // leaving the operator to guess at a password that was never wrong.
      final other = await d.query(
        'staff',
        where: 'username = ? AND active = 1',
        whereArgs: [username],
        limit: 1,
      );
      if (mounted) {
        setState(() {
          _busy = false;
          _error = other.isEmpty
              ? 'Those details do not match an active account'
              : 'That is a ${other.first['role']} account — '
                    'pick ${other.first['role'] == 'manager' ? 'Manager' : 'Staff'} above';
        });
      }
      return;
    }

    final row = rows.first;
    if (row['password_hash'] != PosCoreSchema.hashPassword(widget.productSalt, password)) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Wrong password';
        });
      }
      return;
    }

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

  void _forgotPassword() {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Ask a manager to reset it from Staff, or email '
          '${TheyeSupport.email}.',
          style: GoogleFonts.poppins(),
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: GlassLiquidTheme.accentBlue,
      ),
    );
  }

  Future<Uint8List?> _loginImage() => PosConfig.instance.loginImageBytes();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: GlassLiquidTheme.currentBackground,
      body: Container(
        decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 820;
              final form = _formPanel();
              if (!wide) {
                return Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(GlassLiquidTheme.spacingXLarge),
                    child: form,
                  ),
                );
              }
              return Row(
                children: [
                  Expanded(flex: 1, child: _imagePanel()),
                  Expanded(
                    flex: 1,
                    child: Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(GlassLiquidTheme.spacingXLarge),
                        child: form,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _imagePanel() {
    return FutureBuilder<Uint8List?>(
      future: _loginImage(),
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes != null && bytes.isNotEmpty) {
          return Image.memory(
            bytes,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          );
        }
        return Container(
          decoration: BoxDecoration(gradient: GlassLiquidTheme.glassGradient),
          child: Center(
            child: Icon(
              widget.fallbackIcon,
              color: GlassLiquidTheme.textSecondary,
              size: 140,
            ),
          ),
        );
      },
    );
  }

  Widget _formPanel() {
    final profile = PosConfig.instance.profile;

    return Shortcuts(
      shortcuts: {
        LogicalKeySet(LogicalKeyboardKey.enter): const ActivateIntent(),
        LogicalKeySet(LogicalKeyboardKey.numpadEnter): const ActivateIntent(),
      },
      child: Actions(
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (intent) {
              if (!_busy) _signIn();
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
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
                      fallbackIcon: widget.fallbackIcon,
                      width: 64,
                      height: 64,
                    ),
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingLarge),
                  Text(
                    'Welcome back',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      fontSize: 26,
                      fontWeight: FontWeight.w700,
                      color: GlassLiquidTheme.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sign in to ${profile.companyName.isEmpty ? widget.subtitle : profile.companyName}',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      color: GlassLiquidTheme.textTertiary,
                    ),
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingXLarge),
                  _roleSelector(),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  GlassInputField(
                    controller: _username,
                    labelText: 'Username',
                    hintText: 'manager',
                    prefixIcon: const Icon(Icons.person_outline, size: 18),
                  ),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  GlassInputField(
                    controller: _password,
                    labelText: 'Password',
                    obscureText: _obscure,
                    prefixIcon: const Icon(Icons.lock_outline, size: 18),
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        size: 18,
                      ),
                    ),
                    onSubmitted: (_) => _busy ? null : _signIn(),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Guest mode's door. Only offered when this machine is
                        // linked to a portal — an unlinked one has nowhere to
                        // check a visitor's password, and a button that always
                        // fails is worse than no button.
                        if (PosConfig.instance.profile.usesCloud)
                          TextButton(
                            onPressed: _busy ? null : _signInAsVisitor,
                            child: Text(
                              "I'm a visitor",
                              style: GoogleFonts.poppins(
                                fontSize: 12.5,
                                color: GlassLiquidTheme.textTertiary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          )
                        else
                          const SizedBox.shrink(),
                        TextButton(
                      onPressed: _busy ? null : _forgotPassword,
                      child: Text(
                        'Forgot password?',
                        style: GoogleFonts.poppins(
                          fontSize: 12.5,
                          color: GlassLiquidTheme.accentBlue,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                      ],
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: GlassLiquidTheme.spacingSmall),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                        fontSize: 13,
                        color: GlassLiquidTheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  SizedBox(
                    height: 52,
                    child: GlassButton(
                      onPressed: _busy ? null : _signIn,
                      isLoading: _busy,
                      child: const Text('Sign in'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _roleSelector() => GlassSegmented<String>(
    selected: _role,
    options: const [
      ('staff', 'Staff', Icons.point_of_sale_rounded),
      ('manager', 'Manager', Icons.shield_outlined),
    ],
    onChanged: (v) => setState(() => _role = v),
  );
}

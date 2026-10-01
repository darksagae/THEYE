import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import 'package:theye_pos/cloud.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import 'home_screen.dart';
import 'package:theye_ui/theme.dart';

/// Sign-in screen — the same glass layout the Car Sales System uses:
/// the company's login image fills the left half, the glass form the right.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  String _role = 'staff';

  // Built lazily on first read rather than in initState: hot reload keeps the
  // existing State alive without re-running initState, which would otherwise
  // leave these fields uninitialised and blow up the next build.
  late final AnimationController _formAnimationController = AnimationController(
    duration: const Duration(milliseconds: 1200),
    vsync: this,
  )..forward();

  late final Animation<double> _formAnimation =
      Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(
          parent: _formAnimationController,
          curve: Curves.easeOutCubic,
        ),
      );

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _formAnimationController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;

    HapticFeedback.lightImpact();
    setState(() => _isLoading = true);

    try {
      final d = await PosDatabase.instance.db;
      final username = _usernameController.text.trim();
      final rows = await d.query(
        'staff',
        where: 'username = ? AND role = ? AND active = 1',
        whereArgs: [username, _role],
      );

      if (rows.isEmpty) {
        // Name the actual mistake. The seeded account is a manager, so a first
        // sign-in with Staff selected would otherwise look like a bad password.
        final other = await d.query(
          'staff',
          where: 'username = ? AND active = 1',
          whereArgs: [username],
        );
        _snack(_wrongRoleMessage(other), GlassLiquidTheme.accentRed);
        return;
      }

      final row = rows.first;
      final stored = row['password_plain'] as String?;
      final hashed = row['password_hash'] as String?;
      final entered = _passwordController.text;
      final ok =
          (stored != null && stored == entered) ||
          (hashed != null && hashed == hashPassword(entered));

      if (!ok) {
        _snack('Wrong password', GlassLiquidTheme.accentRed);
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
      HapticFeedback.mediumImpact();
      Navigator.pushReplacement(
        context,
        PageRouteBuilder(
          pageBuilder: (context, animation, _) => const HomeScreen(),
          transitionsBuilder: (context, animation, _, child) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position:
                  Tween<Offset>(
                    begin: const Offset(0.0, 0.1),
                    end: Offset.zero,
                  ).animate(
                    CurvedAnimation(
                      parent: animation,
                      curve: Curves.easeOutCubic,
                    ),
                  ),
              child: child,
            ),
          ),
          transitionDuration: const Duration(milliseconds: 600),
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// The username exists but under the other role, so say which one instead of
  /// leaving the operator guessing at the password.
  String _wrongRoleMessage(List<Map<String, Object?>> matches) {
    if (matches.isEmpty) return 'Username not found';
    final role = '${matches.first['role']}';
    final button = role == 'manager' ? 'Manager' : 'Staff';
    return 'That is a $role account — pick $button above';
  }

  void _snack(String message, Color colour) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GlassLiquidTheme.bodyMedium),
        backgroundColor: colour,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
        ),
      ),
    );
  }

  void _handleForgotPassword() {
    HapticFeedback.lightImpact();
    _snack(
      'Ask your manager to reset it under Staff Shifts, or contact '
      'support@7void.uk.',
      GlassLiquidTheme.accentBlue,
    );
  }

  Future<Uint8List> _logo() => PosConfig.instance.logoBytes();
  Future<Uint8List> _loginImage() => PosConfig.instance.loginImageBytes();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Consumer<ThemeProvider>(
        builder: (context, themeProvider, child) {
          return Container(
            decoration: BoxDecoration(
              gradient: themeProvider.backgroundGradient,
            ),
            child: SafeArea(
              child: Row(
                children: [
                  // Left side - Image section (50%)
                  Expanded(flex: 1, child: _buildLeftSection()),
                  // Right side - Login form (50%)
                  Expanded(flex: 1, child: _buildRightSection()),
                ],
              ),
            ),
          );
        },
      ),
    );
  }


  Widget _buildLeftSection() {
    return FutureBuilder<Uint8List>(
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
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0A0A0A), Color(0xFF1A0A1A), Color(0xFF0A0A2A)],
            ),
          ),
          child: Center(
            child: FaIcon(
              FontAwesomeIcons.store,
              color: GlassLiquidTheme.textPrimary,
              size: 150,
            ),
          ),
        );
      },
    );
  }

  Widget _buildRightSection() {
    return Container(
      padding: const EdgeInsets.all(60),
      child: Center(
        child: Shortcuts(
          shortcuts: {
            LogicalKeySet(LogicalKeyboardKey.enter): const ActivateIntent(),
            LogicalKeySet(LogicalKeyboardKey.numpadEnter):
                const ActivateIntent(),
          },
          child: Actions(
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (intent) {
                  if (!_isLoading) _handleLogin();
                  return null;
                },
              ),
            },
            child: Focus(
              autofocus: true,
              child: SingleChildScrollView(
                child: AnimatedBuilder(
                  animation: _formAnimation,
                  builder: (context, child) {
                    return Transform.translate(
                      offset: Offset(0, 50 * (1 - _formAnimation.value)),
                      child: Opacity(
                        opacity: _formAnimation.value,
                        child: _buildLoginForm(),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoginForm() {
    return Align(
      alignment: Alignment.center,
      child: Container(
        width: 450,
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: GlassLiquidTheme.surfacePanel,
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusXXLarge),
          border: Border.all(color: GlassLiquidTheme.borderStandard),
          boxShadow: [
            BoxShadow(
              color: GlassLiquidTheme.glassShadowLarge,
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        padding: const EdgeInsets.all(GlassLiquidTheme.spacingXXLarge),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: GlassLiquidTheme.spacingLarge),
              _buildRoleSelector(),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              _buildUsernameField(),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              _buildPasswordField(),
              const SizedBox(height: GlassLiquidTheme.spacingXSmall),
              _buildForgotPassword(),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              _buildLoginButton(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final company = PosConfig.instance.profile.companyName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Logo (original shape)
        Center(
          child: SizedBox(
            width: 140,
            height: 80,
            child: FutureBuilder<Uint8List>(
              future: _logo(),
              builder: (context, snapshot) {
                final bytes = snapshot.data;
                if (bytes != null && bytes.isNotEmpty) {
                  return Image.memory(bytes, fit: BoxFit.contain);
                }
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
        const SizedBox(height: GlassLiquidTheme.spacingLarge),
        Text(
          'Welcome Back',
          style: GlassLiquidTheme.heading1.copyWith(
            fontSize: 32,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: GlassLiquidTheme.spacingSmall),
        Text(
          'Sign in to continue to ${company.isEmpty ? 'Agri POS' : company}',
          style: GlassLiquidTheme.bodyLarge.copyWith(
            color: GlassLiquidTheme.textSecondary,
          ),
        ),
      ],
    );
  }

  /// Staff and managers sign in through the same screen; the choice decides
  /// which account the credentials are checked against and which tabs open.
  Widget _buildRoleSelector() {
    Widget option(String value, String label, IconData icon) {
      final selected = _role == value;
      return Expanded(
        child: GestureDetector(
          onTap: () {
            if (_isLoading) return;
            HapticFeedback.selectionClick();
            setState(() => _role = value);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(
              vertical: GlassLiquidTheme.spacingSmall,
            ),
            decoration: BoxDecoration(
              color: selected
                  ? GlassLiquidTheme.accentBlue.withOpacity(0.2)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(
                GlassLiquidTheme.radiusMedium,
              ),
              border: Border.all(
                color: selected
                    ? GlassLiquidTheme.accentBlue.withOpacity(0.5)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FaIcon(
                  icon,
                  size: 14,
                  color: selected
                      ? GlassLiquidTheme.textPrimary
                      : GlassLiquidTheme.textTertiary,
                ),
                const SizedBox(width: GlassLiquidTheme.spacingSmall),
                Text(
                  label,
                  style: GlassLiquidTheme.bodyMedium.copyWith(
                    color: selected
                        ? GlassLiquidTheme.textPrimary
                        : GlassLiquidTheme.textTertiary,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return GlassContainer(
      padding: const EdgeInsets.all(4),
      borderRadius: GlassLiquidTheme.radiusMedium,
      backgroundColor: GlassLiquidTheme.glassPrimary,
      child: Row(
        children: [
          option('staff', 'Staff', FontAwesomeIcons.cashRegister),
          option('manager', 'Manager', FontAwesomeIcons.userShield),
        ],
      ),
    );
  }

  Widget _buildUsernameField() {
    return GlassInputField(
      controller: _usernameController,
      hintText: 'Enter your username',
      prefixIcon: FaIcon(
        FontAwesomeIcons.user,
        color: GlassLiquidTheme.textSecondary,
        size: 16,
      ),
      validator: (value) {
        if (value == null || value.isEmpty) {
          return 'Please enter your username';
        }
        return null;
      },
    );
  }

  Widget _buildPasswordField() {
    return GlassInputField(
      controller: _passwordController,
      hintText: 'Enter your password',
      obscureText: _obscurePassword,
      prefixIcon: FaIcon(
        FontAwesomeIcons.lock,
        color: GlassLiquidTheme.textSecondary,
        size: 16,
      ),
      suffixIcon: IconButton(
        onPressed: () {
          setState(() {
            _obscurePassword = !_obscurePassword;
          });
        },
        icon: FaIcon(
          _obscurePassword ? FontAwesomeIcons.eyeSlash : FontAwesomeIcons.eye,
          color: GlassLiquidTheme.textSecondary,
          size: 16,
        ),
      ),
      validator: (value) {
        if (value == null || value.isEmpty) {
          return 'Please enter your password';
        }
        return null;
      },
    );
  }

  /// Signs in somebody who is not on this machine's staff list.
  ///
  /// The product then runs against a scratch database in temp, seeded from the
  /// visitor's own cloud records. That redirection is `TheyeStorage
  /// .databaseFile()`'s doing — it returns the scratch path while a guest is
  /// active — so `PosDatabase` opens it without knowing guests exist. This
  /// button is only safe on a product whose database goes through
  /// `TheyeStorage`; on one that builds its own path it would open the
  /// **owner's** records and pull a stranger's rows into them.
  Future<void> _signInAsVisitor() async {
    final ok = await showGuestSignIn(
      context,
      product: 'agri_pos',
      // This product's own config, not theye_pos's: it keeps its own
      // PosConfig, and the shared one is never configured here.
      portalUrl: PosConfig.instance.profile.portalUrl,
      openScratch: () => PosDatabase.instance.db,
    );
    if (!ok || !mounted) return;

    // A visitor is `staff`, never `manager`. Their own shop may have made them
    // one, but a manager's screens at this counter show *this* counter's
    // settings, and a guest has no business in them.
    //
    // `staffId` is -1 rather than a real row: they are not in this machine's
    // staff table and must not be added to it. No shift row either — a shift
    // belongs to the shop, and a guest is not working it.
    final s = Session.instance;
    s.staffId = -1;
    s.username = GuestSession.username ?? 'visitor';
    s.role = 'staff';

    if (!mounted) return;
    HapticFeedback.mediumImpact();
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  Widget _buildForgotPassword() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Guest mode's door, offered only when this machine is linked to a
        // portal. An unlinked one has nowhere to check a visitor's password,
        // and a button that always fails is worse than no button.
        if (PosConfig.instance.profile.usesCloud)
          GlassButton(
            onPressed: _isLoading ? null : _signInAsVisitor,
            backgroundColor: Colors.transparent,
            borderColor: Colors.transparent,
            padding: const EdgeInsets.symmetric(
              horizontal: GlassLiquidTheme.spacingMedium,
              vertical: GlassLiquidTheme.spacingSmall,
            ),
            child: Text(
              "I'm a visitor",
              style: GlassLiquidTheme.bodyMedium.copyWith(
                color: GlassLiquidTheme.textTertiary,
                fontWeight: FontWeight.w500,
              ),
            ),
          )
        else
          const SizedBox.shrink(),
        _forgotPasswordButton(),
      ],
    );
  }

  Widget _forgotPasswordButton() {
    return Align(
      alignment: Alignment.centerRight,
      child: GlassButton(
        onPressed: _isLoading ? null : _handleForgotPassword,
        backgroundColor: Colors.transparent,
        borderColor: Colors.transparent,
        padding: const EdgeInsets.symmetric(
          horizontal: GlassLiquidTheme.spacingMedium,
          vertical: GlassLiquidTheme.spacingSmall,
        ),
        child: Text(
          'Forgot Password?',
          style: GlassLiquidTheme.bodyMedium.copyWith(
            color: GlassLiquidTheme.accentBlue,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildLoginButton() {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: GlassButton(
        onPressed: _isLoading ? null : _handleLogin,
        isEnabled: !_isLoading,
        // Was a 20%-opacity fill under textPrimary text -- washed-out grey
        // on the light theme's white card, and near-invisible in dark mode
        // too. Solid accentBlue with white text, the same fix car sales'
        // login button already made for the same reason.
        backgroundColor: GlassLiquidTheme.accentBlue,
        borderColor: GlassLiquidTheme.accentBlue,
        child: _isLoading
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'Sign In',
                    style: GlassLiquidTheme.bodyLarge.copyWith(
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: GlassLiquidTheme.spacingSmall),
                  const FaIcon(
                    FontAwesomeIcons.arrowRight,
                    color: Colors.white,
                    size: 16,
                  ),
                ],
              ),
      ),
    );
  }
}

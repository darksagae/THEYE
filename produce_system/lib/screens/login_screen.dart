import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';

import '../config/produce_config.dart';
import '../db/produce_database.dart';
import '../models/models.dart';
import '../theme/glass_liquid_theme.dart';
import '../theme/theme_provider.dart';
import '../widgets/glass_container.dart';
import 'home_screen.dart';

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

  late final Animation<double> _formAnimation = Tween<double>(
    begin: 0.0,
    end: 1.0,
  ).animate(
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
      final d = await ProduceDatabase.instance.db;
      // Owner-only setups hide the selector and have a single account, so the
      // role must not be part of the lookup there — the seeded account is a
      // manager and filtering on the unused 'staff' default would lock it out.
      final username = _usernameController.text.trim();
      final rows = await d.query('accounts',
          where: _separateAccounts
              ? 'username = ? AND role = ? AND active = 1'
              : 'username = ? AND active = 1',
          whereArgs:
              _separateAccounts ? [username, _role] : [username]);

      if (rows.isEmpty) {
        final other = _separateAccounts
            ? await d.query('accounts',
                where: 'username = ? AND active = 1', whereArgs: [username])
            : const <Map<String, Object?>>[];
        _snack(_wrongRoleMessage(other), GlassLiquidTheme.accentRed);
        return;
      }

      final row = rows.first;
      final stored = row['password_plain'] as String?;
      final hashed = row['password_hash'] as String?;
      final entered = _passwordController.text;
      final ok = (stored != null && stored == entered) ||
          (hashed != null && hashed == hashPassword(entered));

      if (!ok) {
        _snack('Wrong password', GlassLiquidTheme.accentRed);
        return;
      }

      final s = Session.instance;
      s.accountId = row['id'] as int;
      s.username = row['username'] as String;
      s.role = row['role'] as String;
      await ProduceDatabase.instance.audit(s.username, 'login', 'role=${s.role}');

      if (!mounted) return;
      HapticFeedback.mediumImpact();
      Navigator.pushReplacement(
        context,
        PageRouteBuilder(
          pageBuilder: (context, animation, _) => const HomeScreen(),
          transitionsBuilder: (context, animation, _, child) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.0, 0.1),
                end: Offset.zero,
              ).animate(CurvedAnimation(
                  parent: animation, curve: Curves.easeOutCubic)),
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

  Future<Uint8List> _logo() => ProduceConfig.instance.logoBytes();
  Future<Uint8List> _loginImage() => ProduceConfig.instance.loginImageBytes();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Consumer<ThemeProvider>(
        builder: (context, themeProvider, child) {
          return Container(
            decoration:
                BoxDecoration(gradient: themeProvider.backgroundGradient),
            child: SafeArea(
              child: Stack(
                children: [
                  Row(
                    children: [
                      // Left side - Image section (50%)
                      Expanded(flex: 1, child: _buildLeftSection()),
                      // Right side - Login form (50%)
                      Expanded(flex: 1, child: _buildRightSection()),
                    ],
                  ),
                  Positioned(top: 0, right: 0, child: _buildWindowButtons()),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildWindowButtons() {
    Widget button(IconData icon, String tip, Future<void> Function() action) =>
        IconButton(
          icon: Icon(icon, size: 16, color: GlassLiquidTheme.textTertiary),
          splashRadius: 16,
          tooltip: tip,
          onPressed: () => action(),
        );
    return Row(children: [
      button(Icons.remove, 'Minimise', windowManager.minimize),
      button(Icons.crop_square, 'Maximise', () async {
        if (await windowManager.isMaximized()) {
          await windowManager.unmaximize();
        } else {
          await windowManager.maximize();
        }
      }),
      button(Icons.close, 'Close', windowManager.close),
    ]);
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
              colors: [
                Color(0xFF0A0A0A),
                Color(0xFF1A0A1A),
                Color(0xFF0A0A2A),
              ],
            ),
          ),
          child: const Center(
            child: FaIcon(FontAwesomeIcons.truck,
                color: Colors.white, size: 150),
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
          color: Colors.white.withOpacity(0.08),
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusXXLarge),
          border: Border.all(color: Colors.white.withOpacity(0.25)),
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
              SizedBox(
                  height: _separateAccounts
                      ? GlassLiquidTheme.spacingLarge
                      : GlassLiquidTheme.spacingXXLarge),
              if (_separateAccounts) ...[
                _buildRoleSelector(),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
              ],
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
    final company = ProduceConfig.instance.profile.companyName;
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
          'Sign in to continue to ${company.isEmpty ? 'Produce System' : company}',
          style: GlassLiquidTheme.bodyLarge.copyWith(
            color: GlassLiquidTheme.textSecondary,
          ),
        ),
      ],
    );
  }

  /// Owner-only businesses never see the selector — there is just one account.
  bool get _separateAccounts =>
      ProduceConfig.instance.profile.staffing == StaffingMode.managerAndStaff;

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
                vertical: GlassLiquidTheme.spacingSmall),
            decoration: BoxDecoration(
              color: selected
                  ? GlassLiquidTheme.accentBlue.withOpacity(0.2)
                  : Colors.transparent,
              borderRadius:
                  BorderRadius.circular(GlassLiquidTheme.radiusMedium),
              border: Border.all(
                color: selected
                    ? GlassLiquidTheme.accentBlue.withOpacity(0.5)
                    : Colors.transparent,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FaIcon(icon,
                    size: 14,
                    color: selected
                        ? Colors.white
                        : GlassLiquidTheme.textTertiary),
                const SizedBox(width: GlassLiquidTheme.spacingSmall),
                Text(
                  label,
                  style: GlassLiquidTheme.bodyMedium.copyWith(
                    color: selected
                        ? Colors.white
                        : GlassLiquidTheme.textTertiary,
                    fontWeight:
                        selected ? FontWeight.w600 : FontWeight.w400,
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
      child: Row(children: [
        option('staff', 'Staff', FontAwesomeIcons.cashRegister),
        option('manager', 'Manager', FontAwesomeIcons.userShield),
      ]),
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

  Widget _buildForgotPassword() {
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
        backgroundColor: GlassLiquidTheme.accentBlue.withOpacity(0.2),
        borderColor: GlassLiquidTheme.accentBlue.withOpacity(0.5),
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

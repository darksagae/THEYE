import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:theye_pos/cloud.dart';
import '../config/cloud_api_config.dart';
import '../services/auth_service.dart';
import '../services/cloud_api_service.dart';
import '../services/company/company_config.dart';
import '../services/guest_profile_snapshot.dart';
import '../services/session_timeout_service.dart';
import '../database/database_helper.dart';
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:theye_ui/theme.dart';
import '../widgets/glass_container.dart';
import '../widgets/company_logo.dart';
import 'home_screen.dart';
import '../models/standard_items.dart';

class GlassLoginScreen extends StatefulWidget {
  const GlassLoginScreen({super.key});

  @override
  State<GlassLoginScreen> createState() => _GlassLoginScreenState();
}

class _GlassLoginScreenState extends State<GlassLoginScreen>
    with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  Timer? _autoLoginDebounce;
  bool _navigatedToHome = false;

  static const Duration _autoLoginDebounceDuration = Duration(milliseconds: 400);
  
  late AnimationController _backgroundAnimationController;
  late AnimationController _formAnimationController;
  late Animation<double> _backgroundAnimation;
  late Animation<double> _formAnimation;

  @override
  void initState() {
    super.initState();
    _backgroundAnimationController = AnimationController(
      duration: const Duration(seconds: 20),
      vsync: this,
    )..repeat();
    
    _formAnimationController = AnimationController(
      duration: const Duration(milliseconds: 1200),
      vsync: this,
    );
    
    _backgroundAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _backgroundAnimationController,
      curve: Curves.easeInOut,
    ));
    
    _formAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(
      parent: _formAnimationController,
      curve: Curves.easeOutCubic,
    ));
    
    _formAnimationController.forward();

    _usernameController.addListener(_onCredentialsChanged);
    _passwordController.addListener(_onCredentialsChanged);
  }

  void _onCredentialsChanged() {
    _autoLoginDebounce?.cancel();
    final username = _usernameController.text.trim();
    final password = _passwordController.text.trim();
    if (username.isEmpty || password.isEmpty) {
      return;
    }
    _autoLoginDebounce = Timer(_autoLoginDebounceDuration, _trySilentAutoLogin);
  }

  /// Runs [validateLogin] when both fields are non-empty. Invalid credentials stay silent.
  Future<void> _trySilentAutoLogin() async {
    if (!mounted || _isLoading || _navigatedToHome) return;
    final username = _usernameController.text.trim();
    final password = _passwordController.text.trim();
    if (username.isEmpty || password.isEmpty) return;

    final ok = await AuthService().validateLogin(username: username, password: password);
    if (!mounted || _isLoading || _navigatedToHome) return;
    if (ok) {
      try {
        final online = await CloudApiService().isServerReachable();
        await _completeLoginSuccess(username, skipCloudLogin: !online);
      } catch (_) {
        _navigatedToHome = false;
      }
    }
  }

  Future<void> _completeLoginSuccess(
    String username, {
    bool freshMachineBind = false,
    bool skipCloudLogin = false,
  }) async {
    if (_navigatedToHome) return;

    final cloud = CloudApiService();
    final password = _passwordController.text;
    // Offline-only companies never sync with cloud, even if the server is reachable.
    // Online/both companies try to reach the server; if it fails, fall back to local.
    final online = !skipCloudLogin &&
        CompanyConfig.instance.cloudEnabled &&
        await cloud.isServerReachable();

    if (online) {
      final loginResult = await cloud.login(
        username: username,
        password: password,
      );
      if (!loginResult.ok) {
        _navigatedToHome = false;
        throw _LoginFlowException(
          loginResult.error ?? 'Login failed',
          code: loginResult.code,
        );
      }

      final shouldWipeLocal = freshMachineBind || loginResult.freshMachineBind;
      if (shouldWipeLocal) {
        await DatabaseHelper().clearAllSalesData();
      }

      await AuthService().bindUserToThisMachine(username);
      await AuthService().upsertLocalPassword(
        username: username,
        password: password,
      );
      await cloud.syncProfileFromCloud();
      await cloud.pushProfileFromPrefs();
      await cloud.syncInvoicesFromCloud();
      await cloud.logActivity('user_login', metadata: await cloud.deviceMetaForActivity());
      await cloud.sendPresence(logActivity: true);
      cloud.startPresenceHeartbeat();
    } else {
      await AuthService().bindUserToThisMachine(username);
      await AuthService().upsertLocalPassword(
        username: username,
        password: password,
      );
    }

    _navigatedToHome = true;
    await AuthService().setCurrentUser(username);
    SessionTimeoutService.instance.startSession();
    if (!mounted) return;
    HapticFeedback.mediumImpact();
    Navigator.pushReplacement(
      context,
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => const HomeScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.0, 0.1),
                end: Offset.zero,
              ).animate(CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
              )),
              child: child,
            ),
          );
        },
        transitionDuration: const Duration(milliseconds: 600),
      ),
    );
  }

  @override
  void dispose() {
    _autoLoginDebounce?.cancel();
    _usernameController.removeListener(_onCredentialsChanged);
    _passwordController.removeListener(_onCredentialsChanged);
    _usernameController.dispose();
    _passwordController.dispose();
    _backgroundAnimationController.dispose();
    _formAnimationController.dispose();
    super.dispose();
  }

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
                  Expanded(
                    flex: 1,
                    child: _buildLeftSection(),
                  ),
                  // Right side - Login form (50%)
                  Expanded(
                    flex: 1,
                    child: _buildRightSection(),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildLeftSection() {
    return Container(
      child: Image.asset(
        'assets/login/login.png',
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (context, error, stackTrace) {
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
            child: const Center(
              child: FaIcon(
                FontAwesomeIcons.car,
                color: Colors.white,
                size: 150,
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildRightSection() {
    return Container(
      padding: const EdgeInsets.all(60),
      child: Center(
        child: Shortcuts(
          shortcuts: {
            LogicalKeySet(LogicalKeyboardKey.enter): const ActivateIntent(),
            LogicalKeySet(LogicalKeyboardKey.numpadEnter): const ActivateIntent(),
          },
          child: Actions(
            actions: {
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (intent) {
                  if (!_isLoading) {
                    _handleLogin();
                  }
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
          // Was a literal white wash -- fine over the dark image on the
          // left, unreadable over a light page: an 8%-white card on a
          // near-white background has no visible edge. `surfacePanel` is
          // the same fill every card in this product now uses (see
          // widgets/glass_container.dart), so the login form matches
          // rather than being its own one-off.
          color: GlassLiquidTheme.surfacePanel,
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusXXLarge),
          border: Border.all(
            color: GlassLiquidTheme.borderStandard,
          ),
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
            // Logo and header
            _buildHeader(),
            const SizedBox(height: GlassLiquidTheme.spacingXXLarge),
            
            // Username field
            _buildUsernameField(),
            const SizedBox(height: GlassLiquidTheme.spacingLarge),
            
            // Password field
            _buildPasswordField(),
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
            
            // Forgot password
            _buildForgotPassword(),
            const SizedBox(height: GlassLiquidTheme.spacingXLarge),
            
            // Sign in button
            _buildLoginButton(),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Logo (original shape)
        Center(
          child: const SizedBox(
            width: 140,
            height: 80,
            child: CompanyLogo(fit: BoxFit.contain),
          ),
        ),
        const SizedBox(height: GlassLiquidTheme.spacingLarge),
        
        // Title
        Text(
          'Welcome Back',
          style: GlassLiquidTheme.heading1.copyWith(
            fontSize: 32,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: GlassLiquidTheme.spacingSmall),
        Text(
          'Sign in to continue to ${StandardItems.companyName}',
          style: GlassLiquidTheme.bodyLarge.copyWith(
            color: GlassLiquidTheme.textSecondary,
          ),
        ),
      ],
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
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // Guest mode's door, offered only when this machine is linked to a
        // cloud. An offline-only install has nowhere to check a visitor's
        // password against, and a button that always fails is worse than no
        // button at all.
        if (CompanyConfig.instance.cloudEnabled)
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
        GlassButton(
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
      ],
    );
  }

  /// Signs in somebody who is not on this machine's staff list.
  ///
  /// The product then runs against a scratch database in temp, seeded from
  /// the visitor's own cloud records -- `DatabaseHelper.resolvePaths()`
  /// redirects there for as long as `GuestSession.isActive`, so this button
  /// is safe precisely because every read and write in this product already
  /// goes through `DatabaseHelper`. The host's own database is never opened.
  ///
  /// This machine's own profile fields (name, email, phone, photo) are
  /// snapshotted first, for the same reason: unlike the other four products
  /// this shares guest mode with, car sales keeps those in SharedPreferences
  /// rather than in memory, and `GuestSession` alone does not know to
  /// protect them. See `GuestProfileSnapshot`.
  Future<void> _signInAsVisitor() async {
    final ok = await showGuestSignIn(
      context,
      product: 'car_sales_system',
      // Not theye_pos's own config -- this product predates it and keeps
      // its sync address under its own name. See CloudUplink.attach().
      portalUrl: CloudApiConfig.baseUrl,
      openScratch: () => DatabaseHelper().database,
    );
    if (!ok || !mounted) return;

    await GuestProfileSnapshot.save();

    // A visitor is staff, never an admin. They are not added to this
    // machine's local user list -- `AuthService.isAdmin` finds no record for
    // them and defaults to false -- and no password is left behind: a guest
    // leaves nothing.
    await AuthService().setCurrentUser(GuestSession.username ?? 'visitor');
    SessionTimeoutService.instance.startSession();

    if (!mounted) return;
    HapticFeedback.mediumImpact();
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  /// Opens the security-question recovery dialog -- the same two-step
  /// question-then-answer flow the web already offers (`web_core`'s
  /// `SignIn` component), and the pattern the client reference (`nsb`)
  /// recovery is built on: find the account by email, answer the question
  /// an admin set for it, walk out with a new password and the username
  /// that goes with it. Only reaches anything on a hybrid or online
  /// install -- there is no portal to ask on an offline-only one, and the
  /// dialog says so rather than pretending to try.
  Future<void> _handleForgotPassword() async {
    HapticFeedback.lightImpact();
    await showDialog<void>(
      context: context,
      builder: (_) => const _RecoveryDialog(),
    );
  }

  Widget _buildLoginButton() {
    return SizedBox(
      width: double.infinity,
      height: 56,
      child: GlassButton(
        onPressed: _isLoading ? null : _handleLogin,
        isEnabled: !_isLoading,
        // Was a 20%-opacity fill under white text -- white-on-near-white,
        // unreadable on the light theme this product ships in. Every other
        // primary action in the app (Data Management's exports, the invoice
        // form's save button, main.dart's own ElevatedButtonThemeData) uses
        // solid accentBlue for exactly this reason; this was the one button
        // that didn't.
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
                  FaIcon(
                    FontAwesomeIcons.arrowRight,
                    color: Colors.white,
                    size: 16,
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _handleLogin() async {
    _autoLoginDebounce?.cancel();
    if (!_formKey.currentState!.validate()) {
      return;
    }

    HapticFeedback.lightImpact();
    setState(() {
      _isLoading = true;
    });

    final username = _usernameController.text.trim();
    final password = _passwordController.text.trim();
    final cloud = CloudApiService();
    final online = await cloud.isServerReachable();

    try {
      var authCheck = await AuthService().checkLogin(username: username, password: password);

      // Online: cloud may have newer credentials (admin password reset, new machine).
      if (!authCheck.ok && online) {
        final cloudLogin = await cloud.login(username: username, password: password);
        if (cloudLogin.ok) {
          await AuthService().upsertLocalPassword(username: username, password: password);
          authCheck = AuthCheckResult.success;
        } else if (cloudLogin.code == 'machine_not_bound' && mounted) {
          final link = await _confirmLinkDevice();
          if (link == true) {
            setState(() => _isLoading = true);
            final bind = await cloud.bindThisMachine(
              username: username,
              password: password,
            );
            if (!bind.ok) {
              await _showLoginError(bind.error ?? 'Could not link this device');
              return;
            }
            await AuthService().upsertLocalPassword(username: username, password: password);
            await AuthService().bindUserToThisMachine(username);
            try {
              await _completeLoginSuccess(username, freshMachineBind: true);
            } on _LoginFlowException catch (retry) {
              await _showLoginError(retry.error ?? 'Login failed');
            }
            return;
          }
          await _showLoginError(cloudLogin.error ?? 'This device is not linked to your account');
          return;
        } else {
          await _showLoginError(
            cloudLogin.error ?? 'Invalid username or password',
          );
          return;
        }
      }

      if (!authCheck.ok) {
        await _showLoginError(
          online
              ? (authCheck.error ?? 'Invalid username or password')
              : '${authCheck.error ?? 'Invalid username or password'}. '
                  'If your password was reset, connect to the internet and sign in again.',
        );
        return;
      }

      await _completeLoginSuccess(username, skipCloudLogin: !online);
    } on _LoginFlowException catch (e) {
      if (e.code == 'machine_not_bound' && mounted && online) {
        final link = await _confirmLinkDevice();
        if (link == true) {
          setState(() => _isLoading = true);
          final bind = await cloud.bindThisMachine(
            username: username,
            password: password,
          );
          if (!bind.ok) {
            await _showLoginError(bind.error ?? 'Could not link this device');
            return;
          }
          await AuthService().upsertLocalPassword(username: username, password: password);
          await AuthService().bindUserToThisMachine(username);
          try {
            await _completeLoginSuccess(username, freshMachineBind: true);
          } on _LoginFlowException catch (retry) {
            await _showLoginError(retry.error ?? 'Login failed');
          }
          return;
        }
        await _showLoginError(e.error ?? 'This device is not linked to your account');
        return;
      }
      await _showLoginError(
        e.code == 'wrong_machine'
            ? (e.error ?? 'Invalid user for this machine')
            : e.code == 'banned'
                ? (e.error ?? 'You are temporarily banned.')
                : (e.error ?? 'Login failed'),
      );
    } catch (e) {
      await _showLoginError('Login failed');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<bool?> _confirmLinkDevice() async {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Link this device?'),
        content: const Text(
          'This account is not linked to this computer yet. '
          'Link it now so only you can sign in on this machine. '
          'Your invoices will download from the cloud. '
          'You can still use web access from anywhere.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Link device')),
        ],
      ),
    );
  }

  Future<void> _showLoginError(String message) async {
    if (!mounted) return;
    setState(() => _isLoading = false);
    _navigatedToHome = false;
    HapticFeedback.heavyImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GlassLiquidTheme.bodyMedium),
        backgroundColor: GlassLiquidTheme.accentRed,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
        ),
      ),
    );
  }
}

class _LoginFlowException implements Exception {
  final String error;
  final String? code;
  const _LoginFlowException(this.error, {this.code});
}

enum _RecoveryStep { ask, answer, done }

/// "I've forgotten my password" -- find the account by email, answer the
/// question an admin set on it, walk out with a new password. Same two-step
/// shape as `web_core`'s `SignIn` component and the client reference
/// (`nsb`) recovery it was built from: `CloudApiService.recoveryQuestion`
/// then `.recoveryAnswer`, both already wired to the portal's
/// `/api/auth/recover`.
class _RecoveryDialog extends StatefulWidget {
  const _RecoveryDialog();

  @override
  State<_RecoveryDialog> createState() => _RecoveryDialogState();
}

class _RecoveryDialogState extends State<_RecoveryDialog> {
  _RecoveryStep _step = _RecoveryStep.ask;
  final _identifier = TextEditingController();
  final _answer = TextEditingController();
  final _newPassword = TextEditingController();
  String? _question;
  String? _username;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _identifier.dispose();
    _answer.dispose();
    _newPassword.dispose();
    super.dispose();
  }

  Future<void> _askQuestion() async {
    final identifier = _identifier.text.trim();
    if (identifier.isEmpty) {
      setState(() => _error = 'Enter the email address you signed up with');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await CloudApiService().recoveryQuestion(identifier: identifier);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.ok) {
        _question = result.question;
        _step = _RecoveryStep.answer;
      } else {
        _error = result.error;
      }
    });
  }

  Future<void> _submitAnswer() async {
    final answer = _answer.text;
    final newPassword = _newPassword.text;
    if (answer.trim().isEmpty) {
      setState(() => _error = 'Answer the question');
      return;
    }
    if (newPassword.length < 6) {
      setState(() => _error = 'Choose a password of at least 6 characters');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await CloudApiService().recoveryAnswer(
      identifier: _identifier.text.trim(),
      answer: answer,
      newPassword: newPassword,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (result.ok) {
        _username = result.username;
        _step = _RecoveryStep.done;
      } else {
        _error = result.attemptsRemaining != null
            ? '${result.error} (${result.attemptsRemaining} attempt'
                '${result.attemptsRemaining == 1 ? '' : 's'} left)'
            : result.error;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: GlassLiquidTheme.surfaceDialog,
      title: Text(
        _step == _RecoveryStep.done ? "You're back in" : 'Forgotten your password?',
        style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.bold),
      ),
      content: SizedBox(width: 380, child: _stepContent()),
      actions: _actions(),
    );
  }

  Widget _stepContent() {
    switch (_step) {
      case _RecoveryStep.ask:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Enter the email address you signed up with. If a security '
              "question is set on that account, you'll answer it next.",
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 16),
            _field(_identifier, 'Email address', keyboardType: TextInputType.emailAddress),
            if (_error != null) _errorText(),
          ],
        );
      case _RecoveryStep.answer:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _question ?? '',
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            _field(_answer, 'Your answer'),
            const SizedBox(height: 12),
            _field(_newPassword, 'New password', obscure: true),
            if (_error != null) _errorText(),
          ],
        );
      case _RecoveryStep.done:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Your username is ${_username ?? ''}.',
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'Sign in with it and your new password. This resets your portal '
              'password -- the web, the control app, and linking a machine. '
              "This computer's own counter login updates to match it the "
              'next time you sign in here.',
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, fontSize: 13),
            ),
          ],
        );
    }
  }

  Widget _errorText() {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Text(
        _error!,
        style: GoogleFonts.poppins(color: GlassLiquidTheme.accentRed, fontSize: 12.5),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool obscure = false,
    TextInputType? keyboardType,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      autofocus: true,
      style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary),
      ),
    );
  }

  List<Widget> _actions() {
    if (_step == _RecoveryStep.done) {
      return [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text('Sign in', style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary)),
        ),
      ];
    }
    return [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: Text('Cancel', style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary)),
      ),
      TextButton(
        onPressed: _busy ? null : (_step == _RecoveryStep.ask ? _askQuestion : _submitAnswer),
        child: Text(
          _busy
              ? 'Working…'
              : (_step == _RecoveryStep.ask ? 'Find my question' : 'Set my new password'),
          style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
        ),
      ),
    ];
  }
}

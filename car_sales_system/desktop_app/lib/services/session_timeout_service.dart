import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:theye_pos/cloud.dart' show GuestSession;

import 'auth_service.dart';
import 'client_activity_service.dart';
import 'cloud_api_service.dart';
import 'guest_profile_snapshot.dart';
import '../database/database_helper.dart';
import '../screens/glass_login_screen.dart';

/// Tracks user activity while logged in and locks the app after [idleLimit] of inactivity.
class SessionTimeoutService {
  SessionTimeoutService._();
  static final SessionTimeoutService instance = SessionTimeoutService._();

  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  static const Duration idleLimit = Duration(minutes: 5);
  static const Duration _tick = Duration(seconds: 15);

  DateTime _lastActivity = DateTime.now();
  bool _sessionActive = false;
  Timer? _timer;

  bool get isSessionActive => _sessionActive;

  void startSession() {
    _sessionActive = true;
    _lastActivity = DateTime.now();
    _timer?.cancel();
    _timer = Timer.periodic(_tick, (_) => _checkIdle());
  }

  void stopSession() {
    _sessionActive = false;
    _timer?.cancel();
    _timer = null;
  }

  /// Call on pointer, mouse, or keyboard activity while the session is active.
  void recordActivity() {
    if (!_sessionActive) return;
    _lastActivity = DateTime.now();
  }

  /// When the app returns to foreground, lock immediately if still over the limit.
  Future<void> checkIdleOnResume() async {
    if (!_sessionActive) return;
    final user = await AuthService().getCurrentUser();
    if (user == null || user.isEmpty) {
      stopSession();
      return;
    }
    if (DateTime.now().difference(_lastActivity) >= idleLimit) {
      await _lockOut();
    }
  }

  Future<void> _checkIdle() async {
    if (!_sessionActive) return;
    final user = await AuthService().getCurrentUser();
    if (user == null || user.isEmpty) {
      stopSession();
      return;
    }
    if (DateTime.now().difference(_lastActivity) >= idleLimit) {
      await _lockOut();
    }
  }

  /// Sign out because the operator asked to, rather than because they walked
  /// away.
  ///
  /// Until this existed the only route back to the login screen was the idle
  /// timeout below, so somebody handing the machine to a colleague had to wait
  /// five minutes or close the application. Records the sign-out — the cloud
  /// console has always had a place to show it and never received one, because
  /// [ClientActivityService.logUserLogout] had no caller.
  Future<void> signOut() async {
    final username = await AuthService().getCurrentUser();
    // A visitor is not this machine's staff -- there is nowhere on this
    // machine to record their logout against, and the cloud already has its
    // own record of their session ending.
    if (username != null && username.isNotEmpty && !GuestSession.isActive) {
      await ClientActivityService().logUserLogout(username);
    }
    await _endSession();
  }

  Future<void> _lockOut() async {
    // The idle path stays silent: nobody chose this, so there is nothing to
    // report beyond the session ending. It still has to end a guest's
    // session correctly below -- a visitor who walks away is exactly who
    // this machine's owner needs their own database back from soonest.
    await _endSession();
  }

  Future<void> _endSession() async {
    stopSession();
    if (GuestSession.isActive) {
      // A visitor's records and profile go with them. The database
      // connection is closed first so GuestSession.end()'s delete of the
      // scratch file is not fighting a handle still open on it.
      await DatabaseHelper().close();
      await GuestSession.end();
      await GuestProfileSnapshot.restore();
    } else {
      await CloudApiService().logoutCloud();
    }
    await AuthService().clearCurrentUser();
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    nav.pushAndRemoveUntil<void>(
      MaterialPageRoute<void>(builder: (_) => const GlassLoginScreen()),
      (_) => false,
    );
  }
}

/// Wraps the app to bump user activity on pointer and keyboard input.
class SessionActivityWrapper extends StatefulWidget {
  const SessionActivityWrapper({super.key, required this.child});

  final Widget child;

  @override
  State<SessionActivityWrapper> createState() => _SessionActivityWrapperState();
}

class _SessionActivityWrapperState extends State<SessionActivityWrapper> {
  bool _handleKey(KeyEvent event) {
    SessionTimeoutService.instance.recordActivity();
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => SessionTimeoutService.instance.recordActivity(),
      onPointerSignal: (_) => SessionTimeoutService.instance.recordActivity(),
      child: widget.child,
    );
  }
}

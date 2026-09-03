import 'package:sqflite_common/sqlite_api.dart';

import 'pos_core_schema.dart';

/// Who is signed in at this till, right now.
///
/// A process-wide singleton, matching how the existing products do it. There is
/// exactly one person at a till at a time, and every screen needs to know who
/// without threading it through constructors.
class Session {
  Session._();
  static final Session instance = Session._();

  int? staffId;
  String username = '';
  String role = '';
  int? shiftId;

  /// Percentage of sale value earned by this operator, where a product pays
  /// commission. Zero everywhere it does not.
  double commissionRate = 0;

  bool get isManager => role == 'manager';
  bool get isLoggedIn => staffId != null;

  void clear() {
    staffId = null;
    username = '';
    role = '';
    shiftId = null;
    commissionRate = 0;
  }

  /// End the session properly: close the shift, record it, then forget who
  /// this was.
  ///
  /// [clear] on its own is not signing out. A shift row is opened on every
  /// sign-in and is what the drawer reconciliation and the per-operator
  /// figures are grouped by, so a sign-out that does not stamp `logout_at`
  /// leaves that shift open for ever — the till reads as permanently manned by
  /// whoever last used it, and every figure grouped by shift is wrong from
  /// then on.
  ///
  /// Deliberately tolerant of a missing shift: a session restored without one,
  /// or a product that never opened one, should still be able to sign out.
  /// Refusing here would strand somebody at a till they cannot leave.
  Future<void> signOut(Database d) async {
    final who = username;
    final shift = shiftId;

    if (shift != null) {
      await d.update(
        'shifts',
        {'logout_at': DateTime.now().toIso8601String()},
        where: 'id = ? AND logout_at IS NULL',
        whereArgs: [shift],
      );
    }

    if (who.isNotEmpty) {
      await PosCoreSchema.audit(d, operator: who, action: 'sign-out');
    }

    clear();
  }
}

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
}

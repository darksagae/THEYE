import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:control_core/control_core.dart';

/// The primary school's control centre.
///
/// Arrears is its own tab because it is the question a bursar actually asks,
/// and the flat record lists cannot answer it — what a pupil owes is the fees
/// charged to their class minus what they have paid, which the portal joins.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static final _money = NumberFormat('#,##0');
  static final _count = NumberFormat('#,##0');

  @override
  Widget build(BuildContext context) {
    return ControlHome(
      rebuild: (_) => const HomeScreen(),
      tabs: const [
        ('Dashboard', Icons.dashboard, ''),
        ('Pupils', Icons.school, '/api/control/students'),
        ('Fee Desk', Icons.receipt_long, '/api/control/fees'),
        ('Arrears', Icons.account_balance_wallet, '/api/control/arrears'),
        ('Exams', Icons.edit_note, '/api/control/marks'),
        ('Attendance', Icons.fact_check, '/api/control/attendance'),
        ('Audit', Icons.history, '/api/control/audit'),
      ],
      // Guarded on the key rather than defaulted to nought: the portal omits
      // a metric whose table a school has not got, and `?? 0` would print a
      // confident nought about a concept this product does not have.
      tiles: (s) => [
        if (s.containsKey('pupilsOnRoll'))
          ControlTile('Pupils on roll', _count.format(s['pupilsOnRoll'] ?? 0),
            Icons.groups),
        if (s.containsKey('salesToday'))
          ControlTile('Fees today', _money.format(s['salesToday'] ?? 0),
            Icons.today),
        if (s.containsKey('salesWeek'))
          ControlTile('Fees this week', _money.format(s['salesWeek'] ?? 0),
            Icons.calendar_view_week),
        if (s.containsKey('expensesMonth'))
          ControlTile('Spent this month', _money.format(s['expensesMonth'] ?? 0),
            Icons.payments),
      ],
    );
  }
}

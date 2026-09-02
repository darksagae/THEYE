import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:control_core/control_core.dart';

/// The secondary school's control centre.
///
/// There is no Arrears tab, unlike the primary school's. Secondary charges
/// its fee items per **term**, not per class, so the portal's arrears query —
/// which sums `fee_items` for a pupil's class — does not describe this
/// product. A tab that quietly answered a different question would be worse
/// than no tab.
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
        ('Exams', Icons.edit_note, '/api/control/marks'),
        ('Attendance', Icons.fact_check, '/api/control/attendance'),
        ('Teachers', Icons.person, '/api/control/teachers'),
        ('Audit', Icons.history, '/api/control/audit'),
      ],
      // Guarded on the key, not defaulted — see school_manager.
      tiles: (s) => [
        if (s.containsKey('pupilsOnRoll'))
          ControlTile('Students on roll', _count.format(s['pupilsOnRoll'] ?? 0),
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

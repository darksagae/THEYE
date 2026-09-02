import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:control_core/control_core.dart';

/// The registry's control centre.
///
/// Results shows marks and no classification. The regulations that turn a
/// score into a degree class live at the registry, which is where transcripts
/// are printed, and a class worked out here that disagreed with a student's
/// transcript would be the worst thing this product could produce.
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
        ('Students', Icons.school, '/api/control/students'),
        ('Enrolment', Icons.assignment, '/api/control/enrolments'),
        ('Programmes', Icons.account_tree, '/api/control/programmes'),
        ('Fees Desk', Icons.receipt_long, '/api/control/fees'),
        ('Audit', Icons.history, '/api/control/audit'),
      ],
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

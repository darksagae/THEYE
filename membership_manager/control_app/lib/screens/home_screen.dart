import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:control_core/control_core.dart';

/// The club's control centre.
///
/// Check-ins are here to be read, not made. A check-in from a phone two miles
/// away is not a check-in — the front desk at the door is where that happens.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static final _money = NumberFormat('#,##0');

  @override
  Widget build(BuildContext context) {
    return ControlHome(
      rebuild: (_) => const HomeScreen(),
      tabs: const [
        ('Dashboard', Icons.dashboard, ''),
        ('Members', Icons.badge, '/api/control/members'),
        ('Renewals', Icons.event_repeat, '/api/control/subscriptions'),
        ('Payments', Icons.receipt_long, '/api/control/payments'),
        ('Check-ins', Icons.door_front_door, '/api/control/check-ins'),
        ('Expenses', Icons.payments, '/api/control/expenses'),
        ('Audit', Icons.history, '/api/control/audit'),
      ],
      tiles: (s) => [
        if (s.containsKey('salesToday'))
          ControlTile('Taken today', _money.format(s['salesToday'] ?? 0),
            Icons.today),
        if (s.containsKey('salesWeek'))
          ControlTile('Taken this week', _money.format(s['salesWeek'] ?? 0),
            Icons.calendar_view_week),
        if (s.containsKey('expensesMonth'))
          ControlTile('Spent this month', _money.format(s['expensesMonth'] ?? 0),
            Icons.payments),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:control_core/control_core.dart';

/// The letting agent's control centre.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static final _money = NumberFormat('#,##0');

  @override
  Widget build(BuildContext context) {
    return ControlHome(
      rebuild: (_) => const HomeScreen(),
      tabs: const [
        ('Dashboard', Icons.dashboard, ''),
        ('Rent Desk', Icons.receipt_long, '/api/control/rent'),
        ('Charges', Icons.request_quote, '/api/control/charges'),
        ('Tenants', Icons.people, '/api/control/tenants'),
        ('Units', Icons.meeting_room, '/api/control/units'),
        ('Maintenance', Icons.handyman, '/api/control/maintenance'),
        ('Expenses', Icons.payments, '/api/control/expenses'),
        ('Audit', Icons.history, '/api/control/audit'),
      ],
      tiles: (s) => [
        if (s.containsKey('salesToday'))
          ControlTile('Rent today', _money.format(s['salesToday'] ?? 0),
            Icons.today),
        if (s.containsKey('salesWeek'))
          ControlTile('Rent this week', _money.format(s['salesWeek'] ?? 0),
            Icons.calendar_view_week),
        if (s.containsKey('expensesMonth'))
          ControlTile('Spent this month', _money.format(s['expensesMonth'] ?? 0),
            Icons.payments),
      ],
    );
  }
}

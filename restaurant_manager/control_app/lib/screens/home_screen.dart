import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:control_core/control_core.dart';

/// The restaurant's control centre.
///
/// No order terminal and no kitchen screen: both are places where a thing
/// happens in the room, and a ticket sent to the kitchen from somewhere else
/// is a ticket nobody is standing behind. What they record is here.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static final _money = NumberFormat('#,##0');

  @override
  Widget build(BuildContext context) {
    return ControlHome(
      rebuild: (_) => const HomeScreen(),
      tabs: const [
        ('Dashboard', Icons.dashboard, ''),
        ('Orders', Icons.receipt_long, '/api/control/orders'),
        ('Menu', Icons.restaurant_menu, '/api/control/menu'),
        ('Tables', Icons.table_bar, '/api/control/dining-tables'),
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

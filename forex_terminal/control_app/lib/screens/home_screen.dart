import 'package:control_core/control_core.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// The desk's control centre.
///
/// Read-only, and more deliberately so here than anywhere else in the estate.
/// The other control apps let an owner see their shop from a phone; this one
/// looks at an account that can lose money in seconds, and a "close position"
/// button on a phone with an intermittent signal is a way to send an
/// instruction twice and see neither answer. Closing happens at the terminal,
/// where the connection is and where the trader is.
///
/// What it is genuinely useful for is the two questions an owner actually has
/// away from the desk: how much has been made or lost today, and is anyone
/// trading past the limits.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static final _money = NumberFormat('#,##0.00');

  @override
  Widget build(BuildContext context) {
    return ControlHome(
      rebuild: (_) => const HomeScreen(),
      tabs: const [
        ('Dashboard', Icons.dashboard, ''),
        ('Positions', Icons.layers, '/api/control/positions'),
        ('Trades', Icons.receipt_long, '/api/control/trades'),
        // Orders rather than only fills, so a refused order and its reason
        // are visible from here too. That is the row somebody rings up about.
        ('Orders', Icons.list_alt, '/api/control/orders'),
        ('Expenses', Icons.payments, '/api/control/expenses'),
        ('Audit', Icons.history, '/api/control/audit'),
      ],
      tiles: (s) => [
        if (s.containsKey('salesToday'))
          ControlTile(
            'Realised today',
            _money.format(s['salesToday'] ?? 0),
            Icons.today,
          ),
        if (s.containsKey('salesWeek'))
          ControlTile(
            'Realised this week',
            _money.format(s['salesWeek'] ?? 0),
            Icons.calendar_view_week,
          ),
        if (s.containsKey('expensesMonth'))
          ControlTile(
            'Costs this month',
            _money.format(s['expensesMonth'] ?? 0),
            Icons.payments,
          ),
      ],
    );
  }
}

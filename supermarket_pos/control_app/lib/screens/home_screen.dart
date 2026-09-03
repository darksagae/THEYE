import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:control_core/control_core.dart';

/// The control centre's tabs, mirroring the manager's view of the till.
///
/// The shell — rail on a desktop window, drawer on a phone, the record tables
/// and the retry card — is `control_core`'s. What is here is the part that
/// makes this a supermarket's control centre rather than a school's.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static final _money = NumberFormat('#,##0');

  @override
  Widget build(BuildContext context) {
    return ControlHome(
      rebuild: (_) => const HomeScreen(),
      tabs: const [
        ('Dashboard', Icons.dashboard, ''),
        ('Sales Ledger', Icons.receipt_long, '/api/control/sales'),
        ('Inventory', Icons.inventory_2, '/api/control/inventory'),
        ('Loans & Credit', Icons.credit_score, '/api/control/loans'),
        ('Expenses', Icons.payments, '/api/control/expenses'),
        ('Audit Ledger', Icons.fact_check, '/api/control/audit'),
        ('Staff Shifts', Icons.groups, '/api/control/shifts'),
      ],
      tiles: (s) => [
        if (s.containsKey('salesToday'))
          ControlTile('Sales today', _money.format(s['salesToday'] ?? 0),
            Icons.today),
        if (s.containsKey('salesWeek'))
          ControlTile('Sales this week', _money.format(s['salesWeek'] ?? 0),
            Icons.calendar_view_week),
        if (s.containsKey('loansOutstanding'))
          ControlTile('Open loans', _money.format(s['loansOutstanding'] ?? 0),
            Icons.credit_score),
        if (s.containsKey('lowStock'))
          ControlTile('Low stock items', '${s['lowStock'] ?? 0}',
            Icons.warning_amber),
        if (s.containsKey('expensesMonth'))
          ControlTile('Expenses this month',
            _money.format(s['expensesMonth'] ?? 0), Icons.payments),
        if (s.containsKey('onShift'))
          ControlTile('Staff on shift', '${s['onShift'] ?? 0}', Icons.groups),
      ],
    );
  }
}

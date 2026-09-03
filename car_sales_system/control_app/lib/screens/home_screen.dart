import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'package:control_core/control_core.dart';

/// The dealership's control centre.
///
/// This is the estate-standard control app, on the portal like the other
/// eleven. It is not the same thing as `../mobile_app`, which predates the
/// sync: that one opens the database straight from the phone and carries the
/// WhatsApp and email relay, and it stays where it is until the relay has
/// somewhere else to live.
///
/// There is no tax tab. The URA rate tables are deliberately absent from this
/// product's cloud allowlist — a rate card the same for every dealership in
/// the country, and not a record of anything this one did.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  static final _money = NumberFormat('#,##0');

  @override
  Widget build(BuildContext context) {
    return ControlHome(
      rebuild: (_) => const HomeScreen(),
      tabs: const [
        ('Dashboard', Icons.dashboard, ''),
        ('Vehicles', Icons.directions_car, '/api/control/vehicles'),
        ('Customers', Icons.people, '/api/control/customers'),
        ('Invoices', Icons.description, '/api/control/invoices'),
        ('Payments', Icons.payments, '/api/control/payments'),
        ('Chasing', Icons.mark_email_unread, '/api/control/demand-letters'),
        ('Expenses', Icons.receipt_long, '/api/control/expenses'),
        ('Audit', Icons.history, '/api/control/audit'),
      ],
      // Guarded on the key, not defaulted: this product posts no double-entry
      // journal, so the portal returns no takings for it and `?? 0` would
      // print a confident nought for money it never claimed to know about.
      // The money that matters — what is owed on open invoices — is on the
      // Invoices tab, computed from the invoices themselves.
      tiles: (s) => [
        if (s.containsKey('salesToday'))
          ControlTile('Taken today', _money.format(s['salesToday'] ?? 0),
              Icons.today),
        if (s.containsKey('salesWeek'))
          ControlTile('Taken this week', _money.format(s['salesWeek'] ?? 0),
              Icons.calendar_view_week),
        if (s.containsKey('expensesMonth'))
          ControlTile('Spent this month',
              _money.format(s['expensesMonth'] ?? 0), Icons.payments),
      ],
    );
  }
}

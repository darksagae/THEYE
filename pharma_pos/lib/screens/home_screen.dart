import 'package:flutter/material.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import 'audit_screen.dart';
import 'expenses_screen.dart';
import 'inventory_screen.dart';
import 'loans_screen.dart';
import 'login_screen.dart';
import 'manager_stats_screen.dart';
import 'pos_terminal_screen.dart';
import 'sales_ledger_screen.dart';
import 'settings_screen.dart';
import 'staff_shifts_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  List<(String, IconData, Widget)> get _tabs {
    final manager = Session.instance.isManager;
    return [
      ('POS Terminal', Icons.point_of_sale, const PosTerminalScreen()),
      ('Sales Ledger', Icons.receipt_long, const SalesLedgerScreen()),
      if (manager) ...[
        ('Manager Stats', Icons.insights, const ManagerStatsScreen()),
        ('Inventory', Icons.inventory_2, const InventoryScreen()),
        ('Loans & Credit', Icons.credit_score, const LoansScreen()),
        ('Expenses', Icons.payments, const ExpensesScreen()),
        ('Audit Ledger', Icons.fact_check, const AuditScreen()),
        ('Staff Shifts', Icons.groups, const StaffShiftsScreen()),
      ],
      ('Settings', Icons.settings, const SettingsScreen()),
    ];
  }

  Future<void> _logout() async {
    final s = Session.instance;
    final d = await PosDatabase.instance.db;
    if (s.shiftId != null) {
      await d.update(
          'shifts', {'logout_at': DateTime.now().toIso8601String()},
          where: 'id = ?', whereArgs: [s.shiftId]);
    }
    await PosDatabase.instance.audit(s.username, 'logout');
    s.clear();
    if (!mounted) return;
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _tabs;
    final s = Session.instance;
    return Scaffold(
      body: Row(children: [
        NavigationRail(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          extended: MediaQuery.of(context).size.width > 1100,
          minExtendedWidth: 190,
          leading: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(children: [
              const Icon(Icons.storefront, size: 30),
              const SizedBox(height: 6),
              Text(
                PosConfig.instance.profile.companyName,
                style: const TextStyle(
                    fontSize: 11, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              Text('${s.username} · ${s.role}',
                  style:
                      const TextStyle(fontSize: 10, color: Colors.white54)),
            ]),
          ),
          trailing: Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: IconButton(
                  tooltip: 'Log out',
                  icon: const Icon(Icons.logout),
                  onPressed: _logout,
                ),
              ),
            ),
          ),
          destinations: [
            for (final t in tabs)
              NavigationRailDestination(
                  icon: Icon(t.$2), label: Text(t.$1)),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(child: tabs[_index].$3),
      ]),
    );
  }
}

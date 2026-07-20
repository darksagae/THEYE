import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/app_branding.dart';
import '../services/cloud_api.dart';
import 'login_screen.dart';

/// Control-center tabs mirror the manager's view of the POS:
/// Dashboard, Sales Ledger, Inventory, Loans & Credit, Expenses,
/// Audit Ledger, Staff Shifts — all read from the company's own cloud.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  static const _tabs = [
    ('Dashboard', Icons.dashboard, ''),
    ('Sales Ledger', Icons.receipt_long, '/api/control/sales'),
    ('Inventory', Icons.inventory_2, '/api/control/inventory'),
    ('Loans & Credit', Icons.credit_score, '/api/control/loans'),
    ('Expenses', Icons.payments, '/api/control/expenses'),
    ('Audit Ledger', Icons.fact_check, '/api/control/audit'),
    ('Staff Shifts', Icons.groups, '/api/control/shifts'),
  ];

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.of(context).size.width > 800;
    final body = _index == 0
        ? const _DashboardTab()
        : _ListTab(
            key: ValueKey(_index),
            title: _tabs[_index].$1,
            path: _tabs[_index].$3);

    if (wide) {
      // Desktop layout: navigation rail.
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
                const Icon(Icons.monitor_heart, size: 28),
                const SizedBox(height: 6),
                Text(AppBranding.companyName,
                    style: const TextStyle(
                        fontSize: 11, fontWeight: FontWeight.bold),
                    textAlign: TextAlign.center),
              ]),
            ),
            trailing: Expanded(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: IconButton(
                      tooltip: 'Sign out',
                      icon: const Icon(Icons.logout),
                      onPressed: () => Navigator.of(context).pushReplacement(
                          MaterialPageRoute(
                              builder: (_) => const LoginScreen()))),
                ),
              ),
            ),
            destinations: [
              for (final t in _tabs)
                NavigationRailDestination(
                    icon: Icon(t.$2), label: Text(t.$1)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ]),
      );
    }

    // Phone layout: drawer navigation.
    return Scaffold(
      appBar: AppBar(title: Text(_tabs[_index].$1)),
      drawer: Drawer(
        child: ListView(children: [
          DrawerHeader(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                Text(AppBranding.companyName,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
                const Text('Control Center',
                    style: TextStyle(color: Colors.white54, fontSize: 12)),
              ])),
          for (var i = 0; i < _tabs.length; i++)
            ListTile(
              leading: Icon(_tabs[i].$2),
              title: Text(_tabs[i].$1),
              selected: i == _index,
              onTap: () {
                setState(() => _index = i);
                Navigator.pop(context);
              },
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const LoginScreen())),
          ),
        ]),
      ),
      body: body,
    );
  }
}

class _DashboardTab extends StatefulWidget {
  const _DashboardTab();

  @override
  State<_DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<_DashboardTab> {
  final _money = NumberFormat('#,##0');
  Map<String, dynamic>? _summary;
  String? _error;

  Future<void> _load() async {
    setState(() {
      _error = null;
      _summary = null;
    });
    try {
      final s = await CloudApi.instance.summary();
      setState(() => _summary = s);
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return _ErrorState(error: _error!, onRetry: _load);
    if (_summary == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final s = _summary!;
    Widget card(String label, String value, IconData icon) => Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20),
                  const SizedBox(height: 8),
                  Text(value,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.bold)),
                  Text(label,
                      style: const TextStyle(
                          fontSize: 12, color: Colors.white54)),
                ]),
          ),
        );
    return RefreshIndicator(
      onRefresh: _load,
      child: GridView.extent(
        padding: const EdgeInsets.all(16),
        maxCrossAxisExtent: 260,
        childAspectRatio: 1.9,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        children: [
          card('Sales today', _money.format(s['salesToday'] ?? 0),
              Icons.today),
          card('Sales this week', _money.format(s['salesWeek'] ?? 0),
              Icons.calendar_view_week),
          card('Open loans', _money.format(s['loansOutstanding'] ?? 0),
              Icons.credit_score),
          card('Low stock items', '${s['lowStock'] ?? 0}',
              Icons.warning_amber),
          card('Expenses this month', _money.format(s['expensesMonth'] ?? 0),
              Icons.payments),
          card('Staff on shift', '${s['onShift'] ?? 0}', Icons.groups),
        ],
      ),
    );
  }
}

/// Generic table tab: renders whatever rows the portal returns.
class _ListTab extends StatefulWidget {
  final String title;
  final String path;
  const _ListTab({super.key, required this.title, required this.path});

  @override
  State<_ListTab> createState() => _ListTabState();
}

class _ListTabState extends State<_ListTab> {
  List<Map<String, dynamic>>? _rows;
  String? _error;

  Future<void> _load() async {
    setState(() {
      _rows = null;
      _error = null;
    });
    try {
      final rows = await CloudApi.instance.list(widget.path);
      setState(() => _rows = rows);
    } catch (e) {
      setState(() => _error = '$e');
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return _ErrorState(error: _error!, onRetry: _load);
    if (_rows == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_rows!.isEmpty) {
      return const Center(
          child:
              Text('No records yet', style: TextStyle(color: Colors.white38)));
    }
    final cols = _rows!.first.keys.toList();
    return SingleChildScrollView(
      scrollDirection: Axis.vertical,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.all(12),
        child: DataTable(
          columns: [for (final c in cols) DataColumn(label: Text(c))],
          rows: [
            for (final r in _rows!)
              DataRow(cells: [
                for (final c in cols) DataCell(Text('${r[c] ?? ''}')),
              ]),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String error;
  final VoidCallback onRetry;
  const _ErrorState({required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off, size: 40, color: Colors.white38),
          const SizedBox(height: 12),
          Text(error,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white54, fontSize: 13)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry')),
        ]),
      ),
    );
  }
}

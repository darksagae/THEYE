import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';

/// The manager's one-glance view: today, this week, stock alerts, loans.
class ManagerStatsScreen extends StatefulWidget {
  const ManagerStatsScreen({super.key});

  @override
  State<ManagerStatsScreen> createState() => _ManagerStatsScreenState();
}

class _ManagerStatsScreenState extends State<ManagerStatsScreen> {
  final _money = NumberFormat('#,##0');
  double _today = 0, _week = 0, _outstanding = 0, _expensesMonth = 0;
  int _salesToday = 0, _lowStock = 0, _expiringSoon = 0, _openLoans = 0;
  List<Map<String, dynamic>> _topProducts = [];

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final now = DateTime.now();
    final dayStart = DateTime(now.year, now.month, now.day);
    final weekStart = dayStart.subtract(Duration(days: now.weekday - 1));
    final monthStart = DateTime(now.year, now.month);

    Future<double> total(String where, List args) async {
      final r = await d.rawQuery(
          'SELECT COALESCE(SUM(total),0) t FROM sales WHERE $where', args);
      return (r.first['t'] as num).toDouble();
    }

    _today = await total('at >= ?', [dayStart.toIso8601String()]);
    _week = await total('at >= ?', [weekStart.toIso8601String()]);
    final salesToday = await d.rawQuery(
        'SELECT COUNT(*) c FROM sales WHERE at >= ?',
        [dayStart.toIso8601String()]);
    _salesToday = salesToday.first['c'] as int;

    final low = await d.rawQuery(
        'SELECT COUNT(*) c FROM products WHERE active = 1 AND stock_count <= low_stock_threshold');
    _lowStock = low.first['c'] as int;
    final expiring = await d.rawQuery(
        'SELECT COUNT(*) c FROM products WHERE active = 1 AND expiry_date IS NOT NULL AND expiry_date <= ?',
        [now.add(const Duration(days: 30)).toIso8601String()]);
    _expiringSoon = expiring.first['c'] as int;

    final loans = await d.rawQuery(
        "SELECT COUNT(*) c, COALESCE(SUM(balance),0) b FROM loans WHERE status = 'open'");
    _openLoans = loans.first['c'] as int;
    _outstanding = (loans.first['b'] as num).toDouble();

    final exp = await d.rawQuery(
        'SELECT COALESCE(SUM(amount),0) t FROM expenses WHERE at >= ?',
        [monthStart.toIso8601String()]);
    _expensesMonth = (exp.first['t'] as num).toDouble();

    _topProducts = await d.rawQuery('''
      SELECT name, SUM(qty) q, SUM(total) t FROM sale_items
      JOIN sales ON sales.id = sale_items.sale_id
      WHERE sales.at >= ?
      GROUP BY name ORDER BY t DESC LIMIT 8''',
        [weekStart.toIso8601String()]);

    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Widget _card(String label, String value, IconData icon, Color color) =>
      Expanded(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(height: 8),
              Text(value,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold)),
              Text(label,
                  style:
                      const TextStyle(fontSize: 12, color: Colors.white54)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cur = PosConfig.instance.profile.currency;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          const Text('Manager Stats',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const Spacer(),
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          _card('Sales today ($_salesToday receipts)',
              '$cur ${_money.format(_today)}', Icons.today, Colors.greenAccent),
          const SizedBox(width: 10),
          _card('This week', '$cur ${_money.format(_week)}',
              Icons.calendar_view_week, Colors.lightBlueAccent),
          const SizedBox(width: 10),
          _card('Expenses this month', '$cur ${_money.format(_expensesMonth)}',
              Icons.payments, Colors.redAccent),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          _card('Open loans ($_openLoans)',
              '$cur ${_money.format(_outstanding)}', Icons.credit_score,
              Colors.orangeAccent),
          const SizedBox(width: 10),
          _card('Low stock items', '$_lowStock', Icons.warning_amber,
              Colors.orangeAccent),
          const SizedBox(width: 10),
          _card('Expiring within 30 days', '$_expiringSoon', Icons.event_busy,
              Colors.redAccent),
        ]),
        const SizedBox(height: 16),
        const Text('Top sellers this week',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Card(
          child: Column(children: [
            for (final t in _topProducts)
              ListTile(
                dense: true,
                title: Text(t['name'] as String),
                subtitle: Text('${_money.format(t['q'] as num)} sold'),
                trailing: Text('$cur ${_money.format(t['t'] as num)}',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            if (_topProducts.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No sales yet this week',
                      style: TextStyle(color: Colors.white38))),
          ]),
        ),
      ]),
    );
  }
}

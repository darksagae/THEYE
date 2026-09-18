import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import 'package:theye_ui/theme.dart';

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
  int _catalogItems = 0, _stockedItems = 0;
  List<Map<String, dynamic>> _topProducts = [];

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final now = DateTime.now();
    final dayStart = DateTime(now.year, now.month, now.day);
    final weekStart = dayStart.subtract(Duration(days: now.weekday - 1));
    final monthStart = DateTime(now.year, now.month);

    Future<double> total(String where, List args) async {
      final r = await d.rawQuery(
        'SELECT COALESCE(SUM(total),0) t FROM sales WHERE $where',
        args,
      );
      return (r.first['t'] as num).toDouble();
    }

    _today = await total('at >= ?', [dayStart.toIso8601String()]);
    _week = await total('at >= ?', [weekStart.toIso8601String()]);
    final salesToday = await d.rawQuery(
      'SELECT COUNT(*) c FROM sales WHERE at >= ?',
      [dayStart.toIso8601String()],
    );
    _salesToday = salesToday.first['c'] as int;

    final low = await d.rawQuery(
      'SELECT COUNT(*) c FROM products WHERE active = 1 AND stock_count <= low_stock_threshold',
    );
    _lowStock = low.first['c'] as int;
    final expiring = await d.rawQuery(
      'SELECT COUNT(*) c FROM products WHERE active = 1 AND expiry_date IS NOT NULL AND expiry_date <= ?',
      [now.add(const Duration(days: 30)).toIso8601String()],
    );
    _expiringSoon = expiring.first['c'] as int;

    final loans = await d.rawQuery(
      "SELECT COUNT(*) c, COALESCE(SUM(balance),0) b FROM loans WHERE status = 'open'",
    );
    _openLoans = loans.first['c'] as int;
    _outstanding = (loans.first['b'] as num).toDouble();

    final exp = await d.rawQuery(
      'SELECT COALESCE(SUM(amount),0) t FROM expenses WHERE at >= ?',
      [monthStart.toIso8601String()],
    );
    _expensesMonth = (exp.first['t'] as num).toDouble();
    final inventoryCounts = await d.rawQuery('''
      SELECT COUNT(*) AS total,
             SUM(CASE WHEN stock_count > 0 THEN 1 ELSE 0 END) AS stocked
      FROM products WHERE active = 1''');
    _catalogItems = (inventoryCounts.first['total'] as int?) ?? 0;
    _stockedItems = (inventoryCounts.first['stocked'] as int?) ?? 0;

    _topProducts = await d.rawQuery(
      '''
      SELECT name, SUM(qty) q, SUM(total) t FROM sale_items
      JOIN sales ON sales.id = sale_items.sale_id
      WHERE sales.at >= ?
      GROUP BY name ORDER BY t DESC LIMIT 8''',
      [weekStart.toIso8601String()],
    );

    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Widget _card(
    String label,
    String value,
    IconData icon,
    Color color, {
    String? badge,
    double width = 260,
  }) => SizedBox(
    width: width,
    child: GlassStatCard(
      title: label,
      value: value,
      icon: icon,
      color: color,
      badge: badge,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cur = PosConfig.instance.profile.currency;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.insights,
        title: 'Manager Stats',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.arrowsRotate,
            label: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          children: [
            LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth >= 820
                    ? (box.maxWidth - 32) / 3
                    : box.maxWidth >= 540
                    ? (box.maxWidth - 16) / 2
                    : box.maxWidth;
                return Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    _card(
                      'Sales today ($_salesToday receipts)',
                      '$cur ${_money.format(_today)}',
                      FontAwesomeIcons.cashRegister,
                      GlassLiquidTheme.textPrimary,
                      badge: 'TODAY',
                      width: width,
                    ),
                    _card(
                      'This week',
                      '$cur ${_money.format(_week)}',
                      FontAwesomeIcons.calendarWeek,
                      GlassLiquidTheme.textPrimary,
                      width: width,
                    ),
                    _card(
                      'Expenses this month',
                      '$cur ${_money.format(_expensesMonth)}',
                      FontAwesomeIcons.moneyBillWave,
                      GlassLiquidTheme.textPrimary,
                      width: width,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth >= 820
                    ? (box.maxWidth - 32) / 3
                    : box.maxWidth >= 540
                    ? (box.maxWidth - 16) / 2
                    : box.maxWidth;
                return Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  children: [
                    _card(
                      'Open loans ($_openLoans)',
                      '$cur ${_money.format(_outstanding)}',
                      FontAwesomeIcons.handHoldingDollar,
                      GlassLiquidTheme.textPrimary,
                      width: width,
                    ),
                    _card(
                      'Stocked / catalog items',
                      '$_stockedItems / $_catalogItems',
                      FontAwesomeIcons.triangleExclamation,
                      GlassLiquidTheme.textPrimary,
                      badge: '$_lowStock LOW',
                      width: width,
                    ),
                    _card(
                      'Expiring within 30 days',
                      '$_expiringSoon',
                      FontAwesomeIcons.calendarXmark,
                      GlassLiquidTheme.textPrimary,
                      width: width,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            Text(
              'Top sellers this week',
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: GlassLiquidTheme.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            if (_topProducts.isEmpty)
              GlassPanel(
                child: Text(
                  'No sales yet this week',
                  style: TextStyle(color: GlassLiquidTheme.textTertiary),
                ),
              )
            else
              for (final t in _topProducts)
                GlassListCard(
                  icon: FontAwesomeIcons.boxesStacked,
                  iconColor: GlassLiquidTheme.textPrimary,
                  title: t['name'] as String,
                  subtitle: '${_money.format(t['q'] as num)} sold',
                  trailing: Text(
                    '$cur ${_money.format(t['t'] as num)}',
                    style: GoogleFonts.poppins(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

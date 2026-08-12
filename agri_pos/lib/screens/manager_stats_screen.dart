import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../services/manager_stats.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';

/// The manager's one-glance view: today, this week, stock alerts, loans.
class ManagerStatsScreen extends StatefulWidget {
  const ManagerStatsScreen({super.key});

  @override
  State<ManagerStatsScreen> createState() => _ManagerStatsScreenState();
}

class _ManagerStatsScreenState extends State<ManagerStatsScreen> {
  final _money = NumberFormat('#,##0');
  ManagerStats? _stats;
  bool _loading = true;
  String? _error;
  int _request = 0;

  Future<void> _load() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stats = await ManagerStatsService.load();
      if (!mounted || request != _request) return;
      setState(() {
        _stats = stats;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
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
    final stats = _stats;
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
            if (_loading && stats == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error case final error?)
              GlassPanel(
                child: Text(
                  'Statistics could not be loaded: $error',
                  style: const TextStyle(color: GlassLiquidTheme.accentRed),
                ),
              )
            else if (stats != null) ...[
              if (_loading) const LinearProgressIndicator(),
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
                        'Sales today (${stats.receiptsToday} receipts)',
                        '$cur ${_money.format(stats.salesToday)}',
                        FontAwesomeIcons.cashRegister,
                        GlassLiquidTheme.accentGreen,
                        badge: 'TODAY',
                        width: width,
                      ),
                      _card(
                        'This week',
                        '$cur ${_money.format(stats.salesWeek)}',
                        FontAwesomeIcons.calendarWeek,
                        GlassLiquidTheme.accentBlue,
                        width: width,
                      ),
                      _card(
                        'Expenses this month',
                        '$cur ${_money.format(stats.expensesMonth)}',
                        FontAwesomeIcons.moneyBillWave,
                        GlassLiquidTheme.accentRed,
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
                        'Open loans (${stats.openLoans})',
                        '$cur ${_money.format(stats.outstandingLoans)}',
                        FontAwesomeIcons.handHoldingDollar,
                        GlassLiquidTheme.accentOrange,
                        width: width,
                      ),
                      _card(
                        'Stocked / catalog items',
                        '${stats.stockedItems} / ${stats.catalogItems}',
                        FontAwesomeIcons.triangleExclamation,
                        GlassLiquidTheme.accentOrange,
                        badge: '${stats.lowStock} LOW',
                        width: width,
                      ),
                      _card(
                        'Expiring within 30 days',
                        '${stats.expiringSoon}',
                        FontAwesomeIcons.calendarXmark,
                        GlassLiquidTheme.accentRed,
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
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 12),
              if (stats.topProducts.isEmpty)
                GlassPanel(
                  child: Text(
                    stats.hasActivity
                        ? 'No sales have been recorded this week.'
                        : 'No statistics yet. Add inventory or record a sale, '
                              'expense or loan to populate this view.',
                    style: const TextStyle(color: Colors.white54),
                  ),
                )
              else
                for (final t in stats.topProducts)
                  GlassListCard(
                    icon: FontAwesomeIcons.boxesStacked,
                    iconColor: GlassLiquidTheme.accentTeal,
                    title: t.name,
                    subtitle: '${_money.format(t.quantity)} sold',
                    trailing: Text(
                      '$cur ${_money.format(t.total)}',
                      style: GoogleFonts.poppins(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                  ),
            ],
          ],
        ),
      ),
    );
  }
}

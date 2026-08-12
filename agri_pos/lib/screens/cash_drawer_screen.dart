import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';

/// Count the till against expected cash. Expected = opening float + cash taken
/// today (including the cash legs of split sales) − cash refunded today. Any
/// gap is recorded as a variance so shortfalls surface immediately.
class CashDrawerScreen extends StatefulWidget {
  const CashDrawerScreen({super.key});

  @override
  State<CashDrawerScreen> createState() => _CashDrawerScreenState();
}

class _CashDrawerScreenState extends State<CashDrawerScreen> {
  final _money = NumberFormat('#,##0');
  double _cashSales = 0, _cashRefunds = 0;
  List<Map<String, dynamic>> _recs = [];

  double get _expectedTakings => _cashSales - _cashRefunds;

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final now = DateTime.now();
    final dayStart = DateTime(now.year, now.month, now.day).toIso8601String();

    Future<double> one(String sql, List args) async =>
        ((await d.rawQuery(sql, args)).first['t'] as num).toDouble();

    final direct = await one(
        "SELECT COALESCE(SUM(total),0) t FROM sales WHERE channel='cash' AND at >= ?",
        [dayStart]);
    final split = await one(
        "SELECT COALESCE(SUM(sp.amount),0) t FROM sale_payments sp "
        "JOIN sales s ON s.id = sp.sale_id "
        "WHERE sp.channel='cash' AND s.at >= ?",
        [dayStart]);
    final refunds = await one(
        "SELECT COALESCE(SUM(refund_total),0) t FROM returns WHERE channel='cash' AND at >= ?",
        [dayStart]);
    final recs = await d.query('drawer_reconciliations',
        orderBy: 'at DESC', limit: 100);

    if (!mounted) return;
    setState(() {
      _cashSales = direct + split;
      _cashRefunds = refunds;
      _recs = recs;
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _reconcile() async {
    final opening = TextEditingController(text: '0');
    final counted = TextEditingController();
    final note = TextEditingController();
    final cur = PosConfig.instance.profile.currency;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final open = double.tryParse(opening.text.replaceAll(',', '')) ?? 0;
          final count = double.tryParse(counted.text.replaceAll(',', '')) ?? 0;
          final expected = open + _expectedTakings;
          final variance = count - expected;
          return GlassDialog(
            width: 440,
            icon: FontAwesomeIcons.cashRegister,
            title: 'Reconcile cash drawer',
            content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  GlassField(
                      controller: opening,
                      label: 'Opening float',
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setD(() {})),
                  const SizedBox(height: 8),
                  _row('Cash sales today', _cashSales, cur),
                  _row('Less: cash refunds', -_cashRefunds, cur),
                  _row('Expected in drawer', expected, cur, strong: true),
                  const Divider(height: 20),
                  GlassField(
                      controller: counted,
                      label: 'Counted cash',
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setD(() {})),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Variance',
                          style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600)),
                      Text(
                          '${variance >= 0 ? '+' : ''}$cur ${_money.format(variance)}',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: variance.abs() < 1
                                  ? GlassLiquidTheme.accentGreen
                                  : (variance < 0
                                      ? GlassLiquidTheme.accentRed
                                      : GlassLiquidTheme.accentOrange))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  GlassField(controller: note, label: 'Note (optional)'),
                ]),
            actions: [
              GlassDialogButton(
                  label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
              GlassDialogButton(
                primary: true,
                label: 'Save count',
                icon: FontAwesomeIcons.floppyDisk,
                onPressed: () async {
                  if (counted.text.trim().isEmpty) {
                    _toast('Enter the counted cash');
                    return;
                  }
                  final d = await PosDatabase.instance.db;
                  await d.insert('drawer_reconciliations', {
                    'operator': Session.instance.username,
                    'at': DateTime.now().toIso8601String(),
                    'opening_float': open,
                    'cash_sales': _cashSales,
                    'cash_refunds': _cashRefunds,
                    'expected': expected,
                    'counted': count,
                    'variance': variance,
                    'note': note.text.trim(),
                  });
                  await PosDatabase.instance.audit(Session.instance.username,
                      'drawer_reconcile', 'variance=$variance');
                  if (ctx.mounted) Navigator.pop(ctx);
                  _load();
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _row(String label, double amount, String cur, {bool strong = false}) {
    final style = TextStyle(
      color: Colors.white,
      fontSize: strong ? 15 : 13,
      fontWeight: strong ? FontWeight.bold : FontWeight.w500,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text('$cur ${_money.format(amount)}', style: style),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cur = PosConfig.instance.profile.currency;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.point_of_sale,
        title: 'Cash Drawer',
        pill: 'Expected takings: $cur ${_money.format(_expectedTakings)}',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.calculator,
            label: 'Reconcile',
            onPressed: _reconcile,
          ),
        ],
      ),
      child: ListView(children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: GlassStatCard(
                  title: 'Cash sales today',
                  value: '$cur ${_money.format(_cashSales)}',
                  icon: FontAwesomeIcons.moneyBillWave,
                  color: GlassLiquidTheme.accentGreen,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: GlassStatCard(
                  title: 'Cash refunds today',
                  value: '$cur ${_money.format(_cashRefunds)}',
                  icon: FontAwesomeIcons.rotateLeft,
                  color: GlassLiquidTheme.accentRed,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: GlassStatCard(
                  title: 'Expected takings',
                  value: '$cur ${_money.format(_expectedTakings)}',
                  icon: FontAwesomeIcons.cashRegister,
                  color: GlassLiquidTheme.accentBlue,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text('Past counts',
            style: GoogleFonts.poppins(
                fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white)),
        const SizedBox(height: 12),
        if (_recs.isEmpty)
          const GlassEmptyState(
            icon: FontAwesomeIcons.cashRegister,
            title: 'No counts yet',
            subtitle: 'Tap Reconcile to count the till against expected cash',
          )
        else
          for (final r in _recs)
            _reconciliationCard(r, cur),
      ]),
    );
  }

  Widget _reconciliationCard(Map<String, dynamic> r, String cur) {
    final variance = (r['variance'] as num).toDouble();
    final ok = variance.abs() < 1;
    return GlassListCard(
      icon: ok ? FontAwesomeIcons.circleCheck : FontAwesomeIcons.triangleExclamation,
      iconColor: ok
          ? GlassLiquidTheme.accentGreen
          : (variance < 0
              ? GlassLiquidTheme.accentRed
              : GlassLiquidTheme.accentOrange),
      title:
          'Counted $cur ${_money.format(r['counted'] as num)} · expected $cur ${_money.format(r['expected'] as num)}',
      subtitle:
          '${DateFormat('dd MMM yyyy HH:mm').format(DateTime.parse(r['at'] as String))} · ${r['operator']}'
          '${(r['note'] as String).isEmpty ? '' : ' · ${r['note']}'}',
      trailing: Text(
        '${variance >= 0 ? '+' : ''}${_money.format(variance)}',
        style: GoogleFonts.poppins(
          fontWeight: FontWeight.bold,
          fontSize: 15,
          color: ok
              ? GlassLiquidTheme.accentGreen
              : (variance < 0
                  ? GlassLiquidTheme.accentRed
                  : GlassLiquidTheme.accentOrange),
        ),
      ),
    );
  }
}

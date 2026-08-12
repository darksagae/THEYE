import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/ledger.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  final _money = NumberFormat('#,##0');
  List<Map<String, dynamic>> _rows = [];
  String _filter = '';

  List<Map<String, dynamic>> get _visible {
    if (_filter.trim().isEmpty) return _rows;
    final q = _filter.toLowerCase();
    return _rows
        .where((r) =>
            '${r['description']}'.toLowerCase().contains(q) ||
            '${r['category']}'.toLowerCase().contains(q) ||
            '${r['operator']}'.toLowerCase().contains(q))
        .toList();
  }

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final rows =
        await d.query('expenses', orderBy: 'at DESC', limit: 300);
    setState(() => _rows = rows);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _add() async {
    final desc = TextEditingController();
    final amount = TextEditingController();
    final category = TextEditingController(text: 'general');
    await showDialog(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.moneyBillWave,
        title: 'Add expense',
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          GlassField(
              controller: desc, label: 'Description', autofocus: true),
          GlassField(controller: category, label: 'Category'),
          GlassField(
              controller: amount,
              label: 'Amount (shs)',
              keyboardType: TextInputType.number),
        ]),
        actions: [
          GlassDialogButton(
              label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
          GlassDialogButton(
            primary: true,
            label: 'Save',
            icon: FontAwesomeIcons.floppyDisk,
            onPressed: () async {
              final a = double.tryParse(amount.text.replaceAll(',', '')) ?? 0;
              if (desc.text.trim().isEmpty || a <= 0) return;
              final d = await PosDatabase.instance.db;
              await d.insert('expenses', {
                'description': desc.text.trim(),
                'category': category.text.trim(),
                'amount': a,
                'operator': Session.instance.username,
                'at': DateTime.now().toIso8601String(),
              });
              await PosDatabase.instance.audit(
                  Session.instance.username, 'expense', '${desc.text} $a');
              await Ledger.postExpense(
                amount: a,
                memo: desc.text.trim(),
                operator: Session.instance.username,
              );
              if (ctx.mounted) Navigator.pop(ctx);
              _load();
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = PosConfig.instance.profile.currency;
    final total = _rows.fold(0.0, (a, r) => a + (r['amount'] as num).toDouble());
    final rows = _visible;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.payments,
        title: 'Expenses',
        pill: 'Total: $currency ${_money.format(total)}',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.plus,
            label: 'Add expense',
            onPressed: _add,
          ),
        ],
      ),
      search: GlassSearchBar(
        hintText: 'Search expenses...',
        onChanged: (v) => setState(() => _filter = v),
      ),
      child: rows.isEmpty
          ? const GlassEmptyState(
              icon: FontAwesomeIcons.moneyBillWave,
              title: 'No expenses recorded',
              subtitle: 'Add your first expense to start tracking outgoings',
            )
          : ListView.builder(
              itemCount: rows.length,
              itemBuilder: (_, i) {
                final r = rows[i];
                return GlassListCard(
                  icon: FontAwesomeIcons.moneyBillWave,
                  iconColor: GlassLiquidTheme.accentOrange,
                  title: r['description'] as String,
                  subtitle:
                      '${DateFormat('dd MMM HH:mm').format(DateTime.parse(r['at'] as String))} · ${r['category']} · ${r['operator']}',
                  trailing: Text(
                    '$currency ${_money.format(r['amount'] as num)}',
                    style: GoogleFonts.poppins(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                );
              },
            ),
    );
  }
}

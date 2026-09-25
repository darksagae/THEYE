import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/produce_config.dart';
import '../db/ledgers.dart';
import '../db/produce_database.dart';
import 'expenses_loans_tab.dart';
import 'poe_sheet_screen.dart';

/// One person's loan, entry by entry: each time money was given, each POE
/// sheet whose goods paid some of it off, and any cash handed back — with
/// what was still owed after each.
class LoanPersonScreen extends StatefulWidget {
  final String person;

  /// Which ledger: money the yard advanced, or money the yard took.
  final LoanSide side;
  const LoanPersonScreen({
    super.key,
    required this.person,
    this.side = LoanSide.lent,
  });

  @override
  State<LoanPersonScreen> createState() => _LoanPersonScreenState();
}

class _LoanPersonScreenState extends State<LoanPersonScreen> {
  final _money = NumberFormat('#,##0');

  bool get _lent => widget.side == LoanSide.lent;

  /// Newest first, each with the balance it left behind.
  List<({Map<String, dynamic> entry, double after})> _entries = [];
  double _owed = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await ProduceDatabase.instance.db;
    final rows = await d.rawQuery('''
      SELECT e.*, s.name AS sheet_name
        FROM loan_entries e
        LEFT JOIN poe_sheets s ON s.id = e.poe_sheet_id
       WHERE e.person = ? AND e.direction = ?
       ORDER BY e.at, e.id''', [widget.person, widget.side.name]);
    var balance = 0.0;
    final out = <({Map<String, dynamic> entry, double after})>[];
    for (final r in rows) {
      final a = (r['amount'] as num).toDouble();
      balance += r['kind'] == 'given' ? a : -a;
      out.add((entry: r, after: balance));
    }
    if (!mounted) return;
    setState(() {
      _entries = out.reversed.toList();
      _owed = balance;
    });
  }

  @override
  Widget build(BuildContext context) {
    final currency = ProduceConfig.instance.profile.currency;
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) => Scaffold(
        body: Container(
          decoration: BoxDecoration(gradient: themeProvider.backgroundGradient),
          child: SafeArea(
            child: GlassScreen(
              header: GlassHeader(
                icon: FontAwesomeIcons.handHoldingDollar,
                title: widget.person,
                pill: _owed <= 0
                    ? 'Settled'
                    : _lent
                        ? 'Owes $currency ${_money.format(_owed)}'
                        : 'We owe $currency ${_money.format(_owed)}',
                actions: [
                  GlassActionButton(
                    icon: FontAwesomeIcons.arrowLeft,
                    label: 'Back',
                    onPressed: () => Navigator.pop(context),
                  ),
                  GlassActionButton(
                    icon: FontAwesomeIcons.plus,
                    label: _lent ? 'Give more' : 'Took more',
                    onPressed: () async {
                      if (await showLoanDialog(context,
                          kind: 'given',
                          side: widget.side,
                          person: widget.person)) {
                        _load();
                      }
                    },
                  ),
                  if (_owed > 0)
                    GlassActionButton(
                      icon: FontAwesomeIcons.moneyBillWave,
                      label: _lent ? 'Repaid in cash' : 'Paid back in cash',
                      onPressed: () async {
                        if (await showLoanDialog(context,
                            kind: 'repaid',
                            side: widget.side,
                            person: widget.person,
                            owed: _owed)) {
                          _load();
                        }
                      },
                    ),
                ],
              ),
              child: ListView(children: [
                for (final (:entry, :after) in _entries) _card(entry, after),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(Map<String, dynamic> e, double after) {
    final currency = ProduceConfig.instance.profile.currency;
    final kind = e['kind'] as String;
    final given = kind == 'given';
    final when = DateFormat('EEE d MMM yyyy, HH:mm')
        .format(DateTime.parse(e['at'] as String));
    final note = (e['note'] as String?) ?? '';
    final title = switch (kind) {
      'given' => (_lent ? 'Loan given' : 'Money taken') +
          (note.isEmpty ? '' : ' — $note'),
      'settled' => _lent
          ? 'Settled by goods — ${e['sheet_name'] ?? note} POE sheet'
          : 'Paid down by goods — ${e['sheet_name'] ?? note} POE sheet',
      _ => '${_lent ? 'Repaid' : 'Paid back'} in cash'
          '${note.isEmpty ? '' : ' — $note'}',
    };
    final sheetId = e['poe_sheet_id'] as int?;
    return GlassListCard(
      icon: given ? FontAwesomeIcons.arrowUp : FontAwesomeIcons.arrowDown,
      iconColor:
          given ? GlassLiquidTheme.accentOrange : GlassLiquidTheme.accentGreen,
      title: title,
      subtitle: '$when · ${e['operator']} · '
          '${_lent ? 'owed after' : 'we owe after'}: '
          '$currency ${_money.format(after)}',
      trailing: Text(
        '${given ? '+' : '−'} ${_money.format(e['amount'])}',
        style: GoogleFonts.poppins(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: given
                ? GlassLiquidTheme.accentOrange
                : GlassLiquidTheme.accentGreen),
      ),
      onTap: sheetId == null
          ? null
          : () => Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => PoeSheetScreen(sheetId: sheetId))),
    );
  }
}

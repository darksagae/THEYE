import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/produce_config.dart';
import '../db/ledgers.dart';
import '../db/produce_database.dart';
import '../models/models.dart';
import 'day_picker.dart';
import 'loan_person_screen.dart';

final _money = NumberFormat('#,##0');

double _parse(String text) =>
    double.tryParse(text.trim().replaceAll(',', '')) ?? 0;

/// The day's spending, and the money advanced to traders to buy on the
/// business's behalf.
class ExpensesLoansTab extends StatefulWidget {
  const ExpensesLoansTab({super.key});

  @override
  State<ExpensesLoansTab> createState() => _ExpensesLoansTabState();
}

class _ExpensesLoansTabState extends State<ExpensesLoansTab> {
  bool _loans = false;

  @override
  Widget build(BuildContext context) {
    // Who owes the yard, and whom the yard owes, is the manager's business
    // alone — a granted Expenses tab does not come with it, so staff get the
    // expenses screen with no switcher to find.
    if (!Session.instance.seesLoans) {
      return const _ExpensesView(switcher: SizedBox.shrink());
    }
    final switcher = _Switcher(
      loans: _loans,
      onChanged: (v) => setState(() => _loans = v),
    );
    return _loans
        ? _LoansView(switcher: switcher)
        : _ExpensesView(switcher: switcher);
  }
}

class _Switcher extends StatelessWidget {
  final bool loans;
  final ValueChanged<bool> onChanged;
  const _Switcher({required this.loans, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget option(String label, IconData icon, bool value) {
      final selected = loans == value;
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => onChanged(value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? GlassLiquidTheme.surfacePanel : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: selected
                    ? GlassLiquidTheme.borderStandard
                    : Colors.transparent),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            FaIcon(icon,
                size: 13,
                color: selected
                    ? GlassLiquidTheme.textPrimary
                    : GlassLiquidTheme.textTertiary),
            const SizedBox(width: 8),
            Text(label,
                style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected
                        ? GlassLiquidTheme.textPrimary
                        : GlassLiquidTheme.textTertiary)),
          ]),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: GlassLiquidTheme.surfaceChip,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: GlassLiquidTheme.borderStandard),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        option('Expenses', FontAwesomeIcons.receipt, false),
        option('Loans', FontAwesomeIcons.handHoldingDollar, true),
      ]),
    );
  }
}

// ---------------------------------------------------------------- expenses

class _ExpensesView extends StatefulWidget {
  final Widget switcher;
  const _ExpensesView({required this.switcher});

  @override
  State<_ExpensesView> createState() => _ExpensesViewState();
}

class _ExpensesViewState extends State<_ExpensesView> {
  final _what = TextEditingController();
  final _amount = TextEditingController();
  DateTime _day = dayOf(DateTime.now());
  List<Map<String, dynamic>> _rows = [];
  String? _whatError, _amountError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _what.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final d = await ProduceDatabase.instance.db;
    final rows = await d.query('expenses',
        where: 'substr(at, 1, 10) = ?',
        whereArgs: [dayKey(_day)],
        orderBy: 'at DESC');
    if (mounted) setState(() => _rows = rows);
  }

  Future<void> _add() async {
    final what = _what.text.trim();
    final amount = _parse(_amount.text);
    setState(() {
      _whatError = what.isEmpty ? 'Say what it was for' : null;
      _amountError = amount <= 0 ? 'Enter the amount' : null;
    });
    if (_whatError != null || _amountError != null) return;
    // Recorded on the day being looked at, so yesterday's forgotten receipt
    // lands on yesterday.
    final now = DateTime.now();
    final at = DateTime(
        _day.year, _day.month, _day.day, now.hour, now.minute, now.second);
    final d = await ProduceDatabase.instance.db;
    await d.insert('expenses', {
      'description': what,
      'amount': amount,
      'operator': Session.instance.username,
      'at': at.toIso8601String(),
    });
    await ProduceDatabase.instance.audit(Session.instance.username,
        'expense', '$what ${_money.format(amount)}');
    _what.clear();
    _amount.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final currency = ProduceConfig.instance.profile.currency;
    final total =
        _rows.fold<double>(0, (a, r) => a + (r['amount'] as num).toDouble());
    return GlassScreen(
      header: GlassHeader(
        icon: FontAwesomeIcons.wallet,
        title: 'Expenses & Loans',
        pill: '$currency ${_money.format(total)} spent',
        actions: [
          widget.switcher,
          DayPicker(
            day: _day,
            onChanged: (d) {
              setState(() => _day = d);
              _load();
            },
          ),
        ],
      ),
      child: ListView(children: [
        GlassPanel(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: GlassField(
                controller: _what,
                label: 'What was it for',
                hint: 'e.g. Fuel for the lorry, lunch for loaders',
                errorText: _whatError,
                onSubmitted: (_) => _add(),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 200,
              child: GlassField(
                controller: _amount,
                label: 'Amount ($currency)',
                keyboardType: TextInputType.number,
                errorText: _amountError,
                onSubmitted: (_) => _add(),
              ),
            ),
            const SizedBox(width: 12),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: GlassActionButton(
                icon: FontAwesomeIcons.plus,
                label: 'Add expense',
                onPressed: _add,
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        if (_rows.isEmpty)
          const GlassEmptyState(
            icon: FontAwesomeIcons.receipt,
            title: 'No expenses on this day',
            subtitle: 'Anything spent today goes above, as it happens',
          ),
        for (final r in _rows)
          GlassListCard(
            icon: FontAwesomeIcons.receipt,
            iconColor: GlassLiquidTheme.accentRed,
            title: r['description'] as String,
            subtitle:
                '${DateFormat('HH:mm').format(DateTime.parse(r['at'] as String))} · ${r['operator']}',
            trailing: Text(
              '$currency ${_money.format(r['amount'])}',
              style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: GlassLiquidTheme.textPrimary),
            ),
          ),
      ]),
    );
  }
}

// ------------------------------------------------------------------- loans

class _LoansView extends StatefulWidget {
  final Widget switcher;
  const _LoansView({required this.switcher});

  @override
  State<_LoansView> createState() => _LoansViewState();
}

class _LoansViewState extends State<_LoansView> {
  /// Money the yard advanced, and money the yard took, kept apart: a trader
  /// can owe for maize money while the yard owes them for a delivery, and
  /// one figure netting them off would hide both.
  LoanSide _side = LoanSide.lent;
  List<Map<String, dynamic>> _people = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await ProduceDatabase.instance.db;
    final rows = await d.rawQuery('''
      SELECT person,
             SUM(CASE kind WHEN 'given' THEN amount ELSE 0 END) AS given,
             SUM(CASE kind WHEN 'settled' THEN amount ELSE 0 END) AS settled,
             SUM(CASE kind WHEN 'repaid' THEN amount ELSE 0 END) AS repaid,
             SUM(CASE kind WHEN 'given' THEN amount ELSE -amount END) AS owed,
             MAX(at) AS last
        FROM loan_entries
       WHERE direction = ?
       GROUP BY person
       ORDER BY (owed > 0) DESC, last DESC''', [_side.name]);
    if (mounted) setState(() => _people = rows);
  }

  bool get _lent => _side == LoanSide.lent;

  @override
  Widget build(BuildContext context) {
    final currency = ProduceConfig.instance.profile.currency;
    final owed = _people.fold<double>(
        0, (a, p) => a + (p['owed'] as num).toDouble().clamp(0, double.infinity));
    return GlassScreen(
      header: GlassHeader(
        icon: FontAwesomeIcons.wallet,
        title: 'Expenses & Loans',
        pill: _lent
            ? '$currency ${_money.format(owed)} owed to us'
            : '$currency ${_money.format(owed)} we owe',
        actions: [
          widget.switcher,
          _SideSwitch(
            side: _side,
            onChanged: (v) {
              setState(() => _side = v);
              _load();
            },
          ),
          GlassActionButton(
            icon: FontAwesomeIcons.handHoldingDollar,
            label: _lent ? 'Give a loan' : 'Record money taken',
            onPressed: () async {
              if (await showLoanDialog(context,
                  kind: 'given',
                  side: _side,
                  known: [for (final p in _people) p['person'] as String])) {
                _load();
              }
            },
          ),
        ],
      ),
      child: _people.isEmpty
          ? GlassEmptyState(
              icon: FontAwesomeIcons.handHoldingDollar,
              title: _lent ? 'Nothing lent out' : 'Nothing borrowed',
              subtitle: _lent
                  ? 'Money given to someone to buy goods for the business is '
                      'recorded here, and settled when their goods reach the POE'
                  : 'Money the business took is recorded here, and paid down '
                      'when goods leave the store to whoever it was taken from',
            )
          : ListView(children: [
              for (final p in _people)
                GlassListCard(
                  icon: FontAwesomeIcons.handHoldingDollar,
                  iconColor: (p['owed'] as num) > 0
                      ? GlassLiquidTheme.accentOrange
                      : GlassLiquidTheme.accentGreen,
                  title: p['person'] as String,
                  chips: [
                    (p['owed'] as num) > 0
                        ? GlassChip(
                            label: _lent ? 'OWES US' : 'WE OWE',
                            color: GlassLiquidTheme.accentOrange)
                        : GlassChip(
                            label: 'SETTLED',
                            color: GlassLiquidTheme.accentGreen),
                  ],
                  subtitle:
                      '${_lent ? 'Given' : 'Taken'} ${_money.format(p['given'])} · '
                      'settled by goods ${_money.format(p['settled'])}'
                      '${(p['repaid'] as num) > 0 ? ' · ${_lent ? 'repaid' : 'paid back'} ${_money.format(p['repaid'])}' : ''}'
                      ' · last ${DateFormat('d MMM').format(DateTime.parse(p['last'] as String))}',
                  trailing: Text(
                    '$currency ${_money.format(p['owed'])}',
                    style: GoogleFonts.poppins(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: GlassLiquidTheme.textPrimary),
                  ),
                  onTap: () async {
                    await Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => LoanPersonScreen(
                                person: p['person'] as String, side: _side)));
                    _load();
                  },
                ),
            ]),
    );
  }
}

/// Which ledger is on screen: money out of the yard, or money into it.
class _SideSwitch extends StatelessWidget {
  final LoanSide side;
  final ValueChanged<LoanSide> onChanged;
  const _SideSwitch({required this.side, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    Widget option(String label, IconData icon, LoanSide value) {
      final selected = side == value;
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => onChanged(value),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? GlassLiquidTheme.surfacePanel : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: selected
                    ? GlassLiquidTheme.borderStandard
                    : Colors.transparent),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            FaIcon(icon,
                size: 13,
                color: selected
                    ? GlassLiquidTheme.textPrimary
                    : GlassLiquidTheme.textTertiary),
            const SizedBox(width: 8),
            Text(label,
                style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected
                        ? GlassLiquidTheme.textPrimary
                        : GlassLiquidTheme.textTertiary)),
          ]),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: GlassLiquidTheme.surfaceChip,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: GlassLiquidTheme.borderStandard),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        option('We lent', FontAwesomeIcons.arrowUp, LoanSide.lent),
        option('We borrowed', FontAwesomeIcons.arrowDown, LoanSide.borrowed),
      ]),
    );
  }
}

/// Give a loan or record money the business took ([kind] `given`), or record
/// either being paid back in cash ([kind] `repaid`). True when something was
/// recorded.
///
/// `known` are the people already on the books, offered as one tap so the
/// same trader is not written three ways.
Future<bool> showLoanDialog(
  BuildContext context, {
  required String kind,
  LoanSide side = LoanSide.lent,
  String? person,
  double? owed,
  List<String> known = const [],
}) async {
  final currency = ProduceConfig.instance.profile.currency;
  final giving = kind == 'given';
  final lent = side == LoanSide.lent;
  final name = TextEditingController(text: person ?? '');
  final amount = TextEditingController();
  final note = TextEditingController();
  String? nameError, amountError;
  final done = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => GlassDialog(
        icon: giving
            ? FontAwesomeIcons.handHoldingDollar
            : FontAwesomeIcons.moneyBillWave,
        title: giving
            ? (lent ? 'Give a loan' : 'Record money the business took')
            : (lent ? 'Record a cash repayment' : 'Pay some back in cash'),
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassField(
                controller: name,
                label: 'Person',
                helper: giving
                    ? (lent
                        ? 'The name you will write on their POE sheet, so their '
                            'goods settle it'
                        : 'The name on the POE sheet when goods leave the store '
                            'to them, so it pays this down')
                    : null,
                enabled: person == null,
                autofocus: person == null,
                errorText: nameError,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) {
                  if (nameError != null) setD(() => nameError = null);
                },
              ),
              if (person == null && known.isNotEmpty) ...[
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final k in known.take(12))
                    ActionChip(
                      label: Text(k, style: GoogleFonts.poppins(fontSize: 12)),
                      onPressed: () => setD(() => name.text = k),
                    ),
                ]),
                const SizedBox(height: 12),
              ],
              GlassField(
                controller: amount,
                label: 'Amount ($currency)',
                autofocus: person != null,
                keyboardType: TextInputType.number,
                errorText: amountError,
                helper: owed != null
                    ? (lent
                        ? 'Owes $currency ${_money.format(owed)}'
                        : 'We owe $currency ${_money.format(owed)}')
                    : null,
              ),
              GlassField(
                controller: note,
                label: giving ? 'What for' : 'Note',
                hint: giving
                    ? (lent ? 'e.g. to buy maize in Bwera' : 'e.g. cash for the season')
                    : null,
                helper: 'Optional',
              ),
            ]),
        actions: [
          GlassDialogButton(
              label: 'Cancel', onPressed: () => Navigator.pop(ctx, false)),
          GlassDialogButton(
            primary: true,
            label: giving
                ? (lent ? 'Give loan' : 'Record money taken')
                : 'Record repayment',
            icon: FontAwesomeIcons.floppyDisk,
            onPressed: () async {
              final who = normalisePerson(name.text);
              final value = _parse(amount.text);
              setD(() {
                nameError = who.isEmpty ? 'Who is it for?' : null;
                amountError = value <= 0
                    ? 'Enter the amount'
                    : (!giving && owed != null && value > owed)
                        ? 'That is more than is owed'
                        : null;
              });
              if (nameError != null || amountError != null) return;
              final d = await ProduceDatabase.instance.db;
              final op = Session.instance.username;
              if (giving) {
                await Ledgers.giveLoan(d,
                    person: who,
                    amount: value,
                    operator: op,
                    side: side,
                    note: note.text);
              } else {
                await Ledgers.repay(d,
                    person: who,
                    amount: value,
                    operator: op,
                    side: side,
                    note: note.text);
              }
              await ProduceDatabase.instance.audit(op,
                  giving ? 'loan_given' : 'loan_repaid',
                  '$who ${_money.format(value)} (${side.name})');
              if (ctx.mounted) Navigator.pop(ctx, true);
            },
          ),
        ],
      ),
    ),
  );
  return done ?? false;
}

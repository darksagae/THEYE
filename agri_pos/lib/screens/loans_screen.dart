import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/ledger.dart';
import '../services/shortcuts.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';

/// Loans exist only because a customer bought on credit at the POS terminal.
/// This screen tracks who has paid and what remains — loans are never
/// created here.
class LoansScreen extends StatefulWidget {
  const LoansScreen({super.key});

  @override
  State<LoansScreen> createState() => _LoansScreenState();
}

enum _LoanFilter { open, overdue, cleared, all }

class _LoansScreenState extends State<LoansScreen> {
  final _money = NumberFormat('#,##0');
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  List<Map<String, dynamic>> _loans = [];
  _LoanFilter _statusFilter = _LoanFilter.open;
  String _filter = '';
  String? _loadError;

  bool _isOverdue(Map<String, dynamic> loan) {
    if (loan['status'] == 'cleared') return false;
    return DateTime.parse(
      loan['pledged_date'] as String,
    ).isBefore(DateTime.now());
  }

  Future<void> _load() async {
    try {
      final d = await PosDatabase.instance.db;
      final rows = await d.rawQuery('''
      SELECT l.*, s.receipt_no FROM loans l
      JOIN sales s ON s.id = l.sale_id
      ORDER BY l.at DESC''');
      if (!mounted) return;
      setState(() {
        _loans = rows;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = error.toString());
    }
  }

  Future<void> _showLoanDetails(Map<String, dynamic> loan) async {
    final d = await PosDatabase.instance.db;
    final payments = await d.query(
      'loan_payments',
      where: 'loan_id = ?',
      whereArgs: [loan['id']],
      orderBy: 'at DESC',
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.fileInvoiceDollar,
        title: '${loan['customer_name']} · ${loan['receipt_no']}',
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Status: ${(loan['status'] as String).toUpperCase()}\n'
              'Contact: ${loan['contact']}\n'
              'Outstanding: ${PosConfig.instance.profile.currency} '
              '${_money.format(loan['balance'] as num)}\n'
              'Pledged: ${DateFormat('dd MMM yyyy').format(DateTime.parse(loan['pledged_date'] as String))}',
              style: GoogleFonts.poppins(color: Colors.white70, height: 1.6),
            ),
            const SizedBox(height: 14),
            Text(
              'Payment history',
              style: GoogleFonts.poppins(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            if (payments.isEmpty)
              const Text(
                'No later payments recorded',
                style: TextStyle(color: Colors.white38),
              )
            else
              for (final payment in payments)
                Text(
                  '${DateFormat('dd MMM yyyy HH:mm').format(DateTime.parse(payment['at'] as String))} · '
                  '${_money.format(payment['amount'] as num)} · ${payment['operator']}',
                  style: GoogleFonts.poppins(
                    color: Colors.white60,
                    fontSize: 12,
                  ),
                ),
          ],
        ),
        actions: [
          GlassDialogButton(
            label: 'Close',
            onPressed: () => Navigator.pop(ctx),
          ),
          if (loan['status'] != 'cleared')
            GlassDialogButton(
              primary: true,
              label: 'Record payment',
              onPressed: () {
                Navigator.pop(ctx);
                _recordPayment(loan);
              },
            ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _recordPayment(Map<String, dynamic> loan) async {
    final amount = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.handHoldingDollar,
        title: 'Payment from ${loan['customer_name']}',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                'Outstanding: ${PosConfig.instance.profile.currency} ${_money.format(loan['balance'] as num)}',
                style: GoogleFonts.poppins(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: GlassLiquidTheme.accentOrange,
                ),
              ),
            ),
            GlassField(
              controller: amount,
              label: 'Amount paid',
              autofocus: true,
              keyboardType: TextInputType.number,
            ),
          ],
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.pop(ctx),
          ),
          GlassDialogButton(
            primary: true,
            label: 'Record payment',
            icon: FontAwesomeIcons.check,
            onPressed: () async {
              final a = double.tryParse(amount.text.replaceAll(',', '')) ?? 0;
              if (a <= 0) return;
              final oldBalance = (loan['balance'] as num).toDouble();
              if (a > oldBalance) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Payment cannot exceed ${_money.format(oldBalance)}',
                    ),
                  ),
                );
                return;
              }
              final d = await PosDatabase.instance.db;
              final newBalance = oldBalance - a;
              final at = DateTime.now();
              await d.transaction((txn) async {
                await txn.insert('loan_payments', {
                  'loan_id': loan['id'],
                  'amount': a,
                  'operator': Session.instance.username,
                  'at': at.toIso8601String(),
                });
                await txn.update(
                  'loans',
                  {
                    'cash_paid': (loan['cash_paid'] as num).toDouble() + a,
                    'balance': newBalance,
                    'status': newBalance <= 0 ? 'cleared' : 'open',
                  },
                  where: 'id = ?',
                  whereArgs: [loan['id']],
                );
                await Ledger.postLoanPayment(
                  ref: '${loan['customer_name']} #${loan['id']}',
                  amount: a,
                  operator: Session.instance.username,
                  at: at,
                  executor: txn,
                );
              });
              await PosDatabase.instance.audit(
                Session.instance.username,
                'loan_payment',
                '${loan['customer_name']} paid $a',
              );
              if (ctx.mounted) Navigator.pop(ctx);
              _load();
            },
          ),
        ],
      ),
    );
  }

  List<Map<String, dynamic>> get _statusFiltered {
    switch (_statusFilter) {
      case _LoanFilter.open:
        return _loans.where((l) => l['status'] == 'open').toList();
      case _LoanFilter.overdue:
        return _loans.where(_isOverdue).toList();
      case _LoanFilter.cleared:
        return _loans.where((l) => l['status'] == 'cleared').toList();
      case _LoanFilter.all:
        return _loans;
    }
  }

  List<Map<String, dynamic>> get _visible {
    final base = _statusFiltered;
    if (_filter.trim().isEmpty) return base;
    final q = _filter.toLowerCase();
    return base
        .where(
          (l) =>
              '${l['customer_name']}'.toLowerCase().contains(q) ||
              '${l['contact']}'.toLowerCase().contains(q) ||
              '${l['receipt_no']}'.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _cycleStatusFilter() {
    const order = _LoanFilter.values;
    setState(() {
      _statusFilter =
          order[(order.indexOf(_statusFilter) + 1) % order.length];
    });
  }

  String get _statusFilterLabel => switch (_statusFilter) {
    _LoanFilter.open => 'Open only',
    _LoanFilter.overdue => 'Overdue only',
    _LoanFilter.cleared => 'Cleared only',
    _LoanFilter.all => 'All loans',
  };

  List<PosAction> get _actions => [
    PosAction(
      activator: kFindKey,
      label: 'Search',
      onInvoke: () {
        _search.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _search.text.length,
        );
        _searchFocus.requestFocus();
      },
    ),
    PosAction(
      activator: const SingleActivator(LogicalKeyboardKey.keyS, alt: true),
      label: _statusFilterLabel,
      onInvoke: _cycleStatusFilter,
    ),
    PosAction(activator: kRefreshKey, label: 'Reload', onInvoke: _load),
  ];

  @override
  Widget build(BuildContext context) {
    return ScreenShortcuts(actions: _actions, child: _buildBody());
  }

  Widget _buildBody() {
    final currency = PosConfig.instance.profile.currency;
    final outstanding = _loans
        .where((l) => l['status'] == 'open')
        .fold(0.0, (a, l) => a + (l['balance'] as num).toDouble());
    final loans = _visible;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.credit_score,
        title: 'Loans & Credit',
        pill: 'Outstanding: $currency ${_money.format(outstanding)}',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.filter,
            label: _statusFilterLabel,
            onPressed: _cycleStatusFilter,
          ),
        ],
      ),
      search: GlassSearchBar(
        controller: _search,
        focusNode: _searchFocus,
        hintText: 'Search loans by customer, contact or receipt...',
        onChanged: (v) => setState(() => _filter = v),
      ),
      child: _loadError != null
          ? GlassEmptyState(
              icon: FontAwesomeIcons.triangleExclamation,
              title: 'Could not load loans',
              subtitle: _loadError!,
            )
          : loans.isEmpty
          ? GlassEmptyState(
              icon: FontAwesomeIcons.handHoldingDollar,
              title: _statusFilter == _LoanFilter.open
                  ? 'No loans outstanding'
                  : 'No loans in this filter',
              subtitle: _statusFilter == _LoanFilter.open
                  ? 'Credit sales made at the terminal appear here'
                  : 'Try another status filter or reload',
            )
          : ListView.builder(
              itemCount: loans.length,
              itemBuilder: (_, i) {
                final l = loans[i];
                final cleared = l['status'] == 'cleared';
                final overdue = _isOverdue(l);
                return GlassListCard(
                  icon: cleared
                      ? FontAwesomeIcons.circleCheck
                      : FontAwesomeIcons.hourglassHalf,
                  iconColor: cleared
                      ? GlassLiquidTheme.accentGreen
                      : (overdue
                            ? GlassLiquidTheme.accentRed
                            : GlassLiquidTheme.accentOrange),
                  title: '${l['customer_name']} · ${l['contact']}',
                  chips: [
                    if (overdue)
                      const GlassChip(
                        label: 'OVERDUE',
                        color: GlassLiquidTheme.accentRed,
                      ),
                    if (cleared)
                      const GlassChip(
                        label: 'CLEARED',
                        color: GlassLiquidTheme.accentGreen,
                      ),
                  ],
                  subtitle:
                      'Sale ${l['receipt_no']} · paid ${_money.format(l['cash_paid'] as num)} · '
                      'pledged ${DateFormat('dd MMM yyyy').format(DateTime.parse(l['pledged_date'] as String))}',
                  onTap: () => _showLoanDetails(l),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$currency ${_money.format(l['balance'] as num)}',
                        style: GoogleFonts.poppins(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: cleared
                              ? GlassLiquidTheme.accentGreen
                              : GlassLiquidTheme.accentOrange,
                        ),
                      ),
                      if (!cleared)
                        IconButton(
                          tooltip: 'Record payment',
                          icon: const Icon(Icons.attach_money),
                          onPressed: () => _recordPayment(l),
                        ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

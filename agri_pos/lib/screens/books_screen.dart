import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/accounting_export.dart';
import '../services/ledger.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';

enum _Period { month, year, all }

/// The owner's books, plus the export an accountant actually wants: a general
/// journal and a trial balance as CSV for QuickBooks / Xero / Tally.
class BooksScreen extends StatefulWidget {
  const BooksScreen({super.key});

  @override
  State<BooksScreen> createState() => _BooksScreenState();
}

class _BooksScreenState extends State<BooksScreen> {
  final _money = NumberFormat('#,##0');
  _Period _period = _Period.month;
  ProfitAndLoss? _pl;
  List<LedgerBalance> _tb = [];
  InventoryReconciliation? _inventoryReconciliation;
  bool _loading = true;
  bool _postingOpeningBalance = false;
  String? _loadError;

  (DateTime, DateTime) get _range {
    final now = DateTime.now();
    final to = DateTime(now.year, now.month, now.day, 23, 59, 59);
    final from = switch (_period) {
      _Period.month => DateTime(now.year, now.month),
      _Period.year => DateTime(now.year),
      _Period.all => DateTime(2000),
    };
    return (from, to);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final (from, to) = _range;
    try {
      final pl = await Ledger.profitAndLoss(from: from, to: to);
      final tb = await Ledger.trialBalance(from: from, to: to);
      final reconciliation = await Ledger.inventoryReconciliation();
      if (!mounted) return;
      setState(() {
        _pl = pl;
        _tb = tb;
        _inventoryReconciliation = reconciliation;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error.toString();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _establishOpeningBalance() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.scaleBalanced,
        title: 'Establish legacy opening stock?',
        content: Text(
          'This does not change quantities or prices. It posts one auditable '
          'opening-balance journal so stock already present before accounting '
          'journals were introduced becomes the starting point. Use it only '
          'after confirming the displayed physical stock and buying costs.',
          style: GoogleFonts.poppins(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.pop(ctx, false),
          ),
          GlassDialogButton(
            primary: true,
            label: 'Post opening balance',
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _postingOpeningBalance = true);
    try {
      await Ledger.establishInventoryOpeningBalance(
        operator: Session.instance.username,
      );
      await PosDatabase.instance.audit(
        Session.instance.username,
        'inventory_opening_balance',
      );
      await _load();
    } finally {
      if (mounted) setState(() => _postingOpeningBalance = false);
    }
  }

  Future<void> _export(String kind) async {
    final (from, to) = _range;
    try {
      final csv = kind == 'journal'
          ? await AccountingExport.journalCsv(from: from, to: to)
          : await AccountingExport.trialBalanceCsv(from: from, to: to);
      final file = await AccountingExport.save(
        kind == 'journal' ? 'journal' : 'trial_balance',
        csv,
      );
      _toast('Saved to ${file.path}');
    } catch (e) {
      _toast('Export failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cur = PosConfig.instance.profile.currency;
    final pl = _pl;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.account_balance,
        title: 'Books & Export',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.fileCsv,
            label: 'Journal CSV',
            onPressed: () => _export('journal'),
          ),
          GlassActionButton(
            icon: FontAwesomeIcons.scaleBalanced,
            label: 'Trial balance CSV',
            onPressed: () => _export('trial'),
          ),
          GlassActionButton(
            icon: FontAwesomeIcons.arrowsRotate,
            label: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      child: ListView(
        children: [
          SegmentedButton<_Period>(
            segments: const [
              ButtonSegment(value: _Period.month, label: Text('This month')),
              ButtonSegment(value: _Period.year, label: Text('This year')),
              ButtonSegment(value: _Period.all, label: Text('All time')),
            ],
            selected: {_period},
            showSelectedIcon: false,
            onSelectionChanged: (s) {
              setState(() => _period = s.first);
              _load();
            },
          ),
          const SizedBox(height: 16),
          if (_loadError case final error?)
            GlassPanel(
              child: Text(
                'Books could not be loaded: $error',
                style: const TextStyle(color: GlassLiquidTheme.accentRed),
              ),
            )
          else if (_loading && pl == null)
            const GlassPanel(child: Text('Loading…'))
          else if (pl != null)
            GlassPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Profit & Loss',
                    style: GoogleFonts.poppins(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _plRow('Revenue (excl. VAT)', pl.revenue, cur),
                  _plRow('Less: Cost of goods sold', -pl.costOfSales, cur),
                  _plRow('Gross profit', pl.grossProfit, cur, strong: true),
                  _plRow('Less: Operating expenses', -pl.expenses, cur),
                  const Divider(height: 20),
                  _plRow(
                    'Net profit',
                    pl.netProfit,
                    cur,
                    strong: true,
                    highlight: true,
                  ),
                  const SizedBox(height: 8),
                  _plRow('VAT owed to URA', pl.vatCollected, cur),
                ],
              ),
            ),
          const SizedBox(height: 16),
          if (_inventoryReconciliation case final reconciliation?)
            GlassPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        reconciliation.balanced
                            ? Icons.verified
                            : Icons.warning_amber_rounded,
                        color: reconciliation.balanced
                            ? GlassLiquidTheme.accentGreen
                            : GlassLiquidTheme.accentRed,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        reconciliation.balanced
                            ? 'Inventory reconciled'
                            : 'Inventory needs reconciliation',
                        style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _reconciliationRow(
                    'Expected from tracked stock history',
                    reconciliation.expectedValue,
                    cur,
                  ),
                  _reconciliationRow(
                    'Inventory journal account',
                    reconciliation.journalValue,
                    cur,
                  ),
                  _reconciliationRow(
                    'Physical stock × weighted cost',
                    reconciliation.physicalValue,
                    cur,
                  ),
                  _reconciliationRow(
                    'Journal variance',
                    reconciliation.journalVariance,
                    cur,
                    warning: reconciliation.journalVariance.abs() > 0.01,
                  ),
                  _reconciliationRow(
                    'History variance',
                    reconciliation.historyVariance,
                    cur,
                    warning: reconciliation.historyVariance.abs() > 0.01,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    reconciliation.balanced
                        ? 'Tracked movements, journal postings and the current '
                              'stock valuation agree.'
                        : reconciliation.hasLegacyEvidence
                        ? 'Likely cause: ${reconciliation.untrackedProducts} '
                              'products and ${reconciliation.uncostedLegacySales} '
                              'sale lines pre-date inventory journals/cost '
                              'snapshots. Confirm physical counts and buying '
                              'costs, then establish the opening balance once.'
                        : 'This is not classified as legacy data. Review recent '
                              'stock movements and change history; a current '
                              'transaction is missing or inconsistent.',
                    style: GoogleFonts.poppins(
                      color: reconciliation.balanced
                          ? Colors.white70
                          : GlassLiquidTheme.accentRed,
                      fontSize: 12,
                    ),
                  ),
                  if (reconciliation.canEstablishOpeningBalance) ...[
                    const SizedBox(height: 10),
                    GlassActionButton(
                      icon: FontAwesomeIcons.scaleBalanced,
                      label: _postingOpeningBalance
                          ? 'Posting…'
                          : 'Establish opening balance',
                      onPressed: _postingOpeningBalance
                          ? () {}
                          : _establishOpeningBalance,
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 16),
          Text(
            'Trial balance',
            style: GoogleFonts.poppins(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          GlassDataTable(
            columns: const ['Code', 'Account', 'Debit', 'Credit', 'Balance'],
            rows: [
              for (final a in _tb)
                [
                  Text(a.code),
                  Text(a.name),
                  Text(_money.format(a.debit)),
                  Text(_money.format(a.credit)),
                  Text(
                    _money.format(a.balance),
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: a.balance < 0
                          ? GlassLiquidTheme.accentRed
                          : Colors.white,
                    ),
                  ),
                ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _reconciliationRow(
    String label,
    double amount,
    String cur, {
    bool warning = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.poppins(color: Colors.white70, fontSize: 12),
        ),
        Text(
          '$cur ${_money.format(amount)}',
          style: GoogleFonts.poppins(
            color: warning ? GlassLiquidTheme.accentRed : Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );

  Widget _plRow(
    String label,
    double amount,
    String cur, {
    bool strong = false,
    bool highlight = false,
  }) {
    final style = TextStyle(
      color: highlight
          ? (amount >= 0
                ? GlassLiquidTheme.accentGreen
                : GlassLiquidTheme.accentRed)
          : Colors.white,
      fontSize: strong ? 16 : 14,
      fontWeight: strong ? FontWeight.bold : FontWeight.w500,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: style),
          Text('$cur ${_money.format(amount)}', style: style),
        ],
      ),
    );
  }
}

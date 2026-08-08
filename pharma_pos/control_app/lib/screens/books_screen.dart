import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/cloud_api.dart' show BooksSummary, BooksAccount;
import '../services/neon_api.dart';
import '../theme/leon_theme.dart';
import '../widgets/branch_selector.dart';
import '../widgets/control_states.dart';
import '../widgets/leon/leon_bezel_card.dart';
import '../widgets/leon/leon_brand_header.dart';
import '../widgets/leon/leon_section_header.dart';

/// The owner's books — P&L, VAT owed, debtors and the trial balance, built from
/// the journal the till posts. The cashier never sees this; it is the second
/// layer, on the phone.
class BooksScreen extends StatefulWidget {
  const BooksScreen({super.key});

  @override
  State<BooksScreen> createState() => _BooksScreenState();
}

class _BooksScreenState extends State<BooksScreen> {
  final _money = NumberFormat('#,##0');
  BooksSummary? _books;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _books = null;
      _error = null;
    });
    try {
      final b = await NeonApi.instance.books();
      if (mounted) setState(() => _books = b);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceAll('Exception: ', ''));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LeonBrandHeader(title: 'Books'),
          BranchSelector(onChanged: _load),
          const SizedBox(height: 8),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_error != null) return ControlError(error: _error!, onRetry: _load);
    if (_books == null) return const ControlLoading();
    final b = _books!;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
        children: [
          const LeonSectionHeader('Profit & Loss'),
          const SizedBox(height: 10),
          LeonBezelCard(
            child: Column(children: [
              _line('Revenue (excl. VAT)', b.revenue),
              _line('Less: Cost of goods sold', -b.costOfSales),
              _line('Gross profit', b.grossProfit, strong: true),
              _line('Less: Operating expenses', -b.expenses),
              _line('Net profit', b.netProfit, strong: true, highlight: true),
            ]),
          ),
          const SizedBox(height: 22),
          const LeonSectionHeader('Position'),
          const SizedBox(height: 10),
          LeonBezelCard(
            child: Column(children: [
              _line('Debtors (loans owed to you)', b.receivables),
              _line('VAT owed to URA', b.vatCollected),
              _line('Cash on hand', b.cash),
            ]),
          ),
          const SizedBox(height: 22),
          const LeonSectionHeader('Trial balance'),
          const SizedBox(height: 10),
          _TrialBalance(rows: b.trialBalance, money: _money),
        ],
      ),
    );
  }

  Widget _line(String label, double value,
      {bool strong = false, bool highlight = false}) {
    final negative = value < 0;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: LeonColors.accentLight)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(label,
                style: LeonTypography.sans(
                    fontSize: 13,
                    fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
                    color: LeonColors.ink)),
          ),
          Text(
            '${negative ? '(' : ''}${_money.format(value.abs())}${negative ? ')' : ''}',
            style: LeonTypography.num(
              fontSize: highlight ? 18 : 14,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w600,
              color: highlight
                  ? (value < 0 ? const Color(0xFFDC2626) : LeonColors.success)
                  : LeonColors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// The accountant's proof: total debits must equal total credits. A visible
/// mismatch would mean the books are broken.
class _TrialBalance extends StatelessWidget {
  final List<BooksAccount> rows;
  final NumberFormat money;
  const _TrialBalance({required this.rows, required this.money});

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) {
      return LeonBezelCard(
        child: Text('No postings yet',
            style: LeonTypography.sans(color: LeonColors.muted, fontSize: 13)),
      );
    }
    double dr = 0, cr = 0;
    for (final r in rows) {
      dr += r.debit;
      cr += r.credit;
    }
    return LeonBezelCard(
      padding: const EdgeInsets.all(4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          headingRowHeight: 40,
          dataRowMinHeight: 36,
          dataRowMaxHeight: 44,
          columnSpacing: 26,
          columns: [
            DataColumn(label: Text('ACCOUNT', style: LeonTypography.sectionLabel())),
            DataColumn(
                label: Text('DEBIT', style: LeonTypography.sectionLabel()),
                numeric: true),
            DataColumn(
                label: Text('CREDIT', style: LeonTypography.sectionLabel()),
                numeric: true),
          ],
          rows: [
            for (final r in rows)
              DataRow(cells: [
                DataCell(Text(r.name,
                    style: LeonTypography.sans(fontSize: 12))),
                DataCell(Text(r.debit == 0 ? '' : money.format(r.debit),
                    style: LeonTypography.num(fontSize: 12))),
                DataCell(Text(r.credit == 0 ? '' : money.format(r.credit),
                    style: LeonTypography.num(fontSize: 12))),
              ]),
            DataRow(
              color: WidgetStatePropertyAll(LeonColors.accentTint),
              cells: [
                DataCell(Text('TOTAL',
                    style: LeonTypography.sans(
                        fontSize: 12, fontWeight: FontWeight.w700))),
                DataCell(Text(money.format(dr),
                    style: LeonTypography.num(
                        fontSize: 12, fontWeight: FontWeight.w700))),
                DataCell(Text(money.format(cr),
                    style: LeonTypography.num(
                        fontSize: 12, fontWeight: FontWeight.w700))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

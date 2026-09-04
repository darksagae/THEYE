import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';
// The shared keyboard layer. `show`, because this till keeps its own
// Session and PosConfig and a bare import would make those ambiguous.
import 'package:theye_pos/theye_pos.dart'
    show PosAction, ScreenShortcuts, kPeriodKey, kPrintKey, kRefreshKey;

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/receipt_service.dart';
import '../widgets/receipt_preview.dart';

class SalesLedgerScreen extends StatefulWidget {
  const SalesLedgerScreen({super.key});

  @override
  State<SalesLedgerScreen> createState() => _SalesLedgerScreenState();
}

class _SalesLedgerScreenState extends State<SalesLedgerScreen> {
  final _money = NumberFormat('#,##0');
  List<Map<String, dynamic>> _sales = [];
  DateTime _day = DateTime.now();

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final dayStart = DateTime(_day.year, _day.month, _day.day);
    final rows = await d.query(
      'sales',
      where: 'at >= ? AND at < ?',
      whereArgs: [
        dayStart.toIso8601String(),
        dayStart.add(const Duration(days: 1)).toIso8601String(),
      ],
      orderBy: 'at DESC',
    );
    setState(() => _sales = rows);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Rebuild any past receipt from what was banked and put it on screen. The
  /// print button lives inside the preview, so nothing goes to paper unasked.
  Future<void> _viewReceipt(Map<String, dynamic> sale) async {
    final d = await PosDatabase.instance.db;
    final items = await d.query(
      'sale_items',
      where: 'sale_id = ?',
      whereArgs: [sale['id']],
    );
    final cart = [
      for (final it in items)
        CartItem(
          Product(
            id: it['product_id'] as int,
            name: it['name'] as String,
            buyingCost: 0,
            limitPrice: 0,
            retailPrice: (it['unit_price'] as num).toDouble(),
          ),
          (it['qty'] as num).toDouble(),
        ),
    ];
    final bytes = await ReceiptService.build(
      receiptNo: sale['receipt_no'] as String,
      at: DateTime.parse(sale['at'] as String),
      operator: sale['operator'] as String,
      channel: sale['channel'] as String,
      items: cart,
      total: (sale['total'] as num).toDouble(),
      cashReceived: (sale['cash_received'] as num).toDouble(),
      changeDue: (sale['change_due'] as num).toDouble(),
    );
    if (!mounted) return;
    await showReceiptPreview(
      context,
      bytes: bytes,
      receiptNo: sale['receipt_no'] as String,
    );
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
      initialDate: _day,
    );
    if (picked != null) {
      setState(() => _day = picked);
      _load();
    }
  }

  void _shiftDay(int days) {
    final moved = _day.add(Duration(days: days));
    if (moved.isAfter(DateTime.now())) return;
    setState(() => _day = moved);
    _load();
  }

  /// F2 is Tally's change-period key and means exactly the same here. Alt+Left
  /// and Alt+Right walk a day at a time, which is how the ledger is actually
  /// read at closing time.
  List<PosAction> get _actions => [
    PosAction(activator: kPeriodKey, label: 'Change day', onInvoke: _pickDay),
    PosAction(
      activator: const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true),
      label: 'Previous day',
      onInvoke: () => _shiftDay(-1),
    ),
    PosAction(
      activator: const SingleActivator(
        LogicalKeyboardKey.arrowRight,
        alt: true,
      ),
      label: 'Next day',
      onInvoke: DateUtils.isSameDay(_day, DateTime.now())
          ? null
          : () => _shiftDay(1),
    ),
    PosAction(
      activator: kPrintKey,
      label: 'Latest receipt',
      onInvoke: _sales.isEmpty ? null : () => _viewReceipt(_sales.first),
    ),
    PosAction(activator: kRefreshKey, label: 'Reload', onInvoke: _load),
  ];

  @override
  Widget build(BuildContext context) {
    return ScreenShortcuts(actions: _actions, child: _buildBody());
  }

  Widget _buildBody() {
    final currency = PosConfig.instance.profile.currency;
    final total = _sales.fold(
      0.0,
      (a, s) => a + (s['total'] as num).toDouble(),
    );
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.receipt_long,
        title: 'Sales Ledger',
        pill: 'Day total: $currency ${_money.format(total)}',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.calendarDay,
            label: DateFormat('EEE dd MMM yyyy').format(_day),
            onPressed: _pickDay,
          ),
        ],
      ),
      child: _sales.isEmpty
          ? const GlassEmptyState(
              icon: FontAwesomeIcons.receipt,
              title: 'No sales on this day',
              subtitle: 'Pick another day or ring up a sale to get started',
            )
          : ListView.builder(
              itemCount: _sales.length,
              itemBuilder: (_, i) {
                final s = _sales[i];
                final channel = s['channel'] as String;
                return GlassListCard(
                  icon: switch (channel) {
                    'cash' => FontAwesomeIcons.moneyBill,
                    'mobile' => FontAwesomeIcons.mobileScreen,
                    _ => FontAwesomeIcons.creditCard,
                  },
                  iconColor: switch (channel) {
                    'cash' => GlassLiquidTheme.accentGreen,
                    'mobile' => GlassLiquidTheme.accentPurple,
                    _ => GlassLiquidTheme.accentBlue,
                  },
                  title:
                      '${s['receipt_no']} · $currency ${_money.format(s['total'] as num)}',
                  subtitle:
                      '${DateFormat('HH:mm').format(DateTime.parse(s['at'] as String))} · ${s['operator']} · ${channel.toUpperCase()}',
                  trailing: IconButton(
                    tooltip: 'View receipt',
                    icon: const Icon(Icons.receipt_long),
                    onPressed: () => _viewReceipt(s),
                  ),
                  onTap: () => _viewReceipt(s),
                );
              },
            ),
    );
  }
}

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/ledger.dart';
import '../services/receipt_service.dart';
import '../services/shortcuts.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';
import '../widgets/receipt_preview.dart';
import '../widgets/send_receipt_sheet.dart';

class SalesLedgerScreen extends StatefulWidget {
  const SalesLedgerScreen({super.key});

  @override
  State<SalesLedgerScreen> createState() => _SalesLedgerScreenState();
}

class _SalesLedgerScreenState extends State<SalesLedgerScreen> {
  final _money = NumberFormat('#,##0');
  List<Map<String, dynamic>> _sales = [];
  Map<int, List<({String channel, double amount})>> _splitPayments = {};
  Map<int, List<Map<String, dynamic>>> _saleItems = {};
  DateTime _day = DateTime.now();

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final dayStart = DateTime(_day.year, _day.month, _day.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    final rows = await d.rawQuery(
      '''
      SELECT s.*,
        (SELECT COUNT(*) FROM sale_items i
          WHERE i.sale_id = s.id AND i.override_kind != 'none') orange_lines
      FROM sales s
      WHERE s.at >= ? AND s.at < ?
      ORDER BY s.at DESC
      ''',
      [dayStart.toIso8601String(), dayEnd.toIso8601String()],
    );
    final pays = await d.rawQuery(
      '''
      SELECT sp.sale_id, sp.channel, sp.amount FROM sale_payments sp
      JOIN sales s ON s.id = sp.sale_id
      WHERE s.at >= ? AND s.at < ?
      ''',
      [dayStart.toIso8601String(), dayEnd.toIso8601String()],
    );
    final items = await d.rawQuery(
      '''
      SELECT si.* FROM sale_items si
      JOIN sales s ON s.id = si.sale_id
      WHERE s.at >= ? AND s.at < ?
      ORDER BY si.id
      ''',
      [dayStart.toIso8601String(), dayEnd.toIso8601String()],
    );
    final split = <int, List<({String channel, double amount})>>{};
    for (final p in pays) {
      (split[p['sale_id'] as int] ??= []).add((
        channel: p['channel'] as String,
        amount: (p['amount'] as num).toDouble(),
      ));
    }
    final bySale = <int, List<Map<String, dynamic>>>{};
    for (final it in items) {
      (bySale[it['sale_id'] as int] ??= []).add(it);
    }
    setState(() {
      _sales = rows;
      _splitPayments = split;
      _saleItems = bySale;
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Uint8List> _receiptBytes(Map<String, dynamic> sale) async {
    final items = _saleItems[sale['id'] as int] ??
        await (await PosDatabase.instance.db).query(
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
          unitPrice: (it['unit_price'] as num).toDouble(),
          overrideKind: SaleOverrideKind.fromDb(it['override_kind']),
          overrideReason: (it['override_reason'] as String?) ?? '',
          overrideManager: (it['override_manager'] as String?) ?? '',
        ),
    ];
    return ReceiptService.build(
      receiptNo: sale['receipt_no'] as String,
      at: DateTime.parse(sale['at'] as String),
      operator: sale['operator'] as String,
      channel: sale['channel'] as String,
      payMethod: (sale['pay_method'] ?? '') as String,
      items: cart,
      splitLines: _splitPayments[sale['id'] as int] ?? const [],
      total: (sale['total'] as num).toDouble(),
      cashReceived: (sale['cash_received'] as num).toDouble(),
      changeDue: (sale['change_due'] as num).toDouble(),
    );
  }

  void _sendReceipt(Map<String, dynamic> sale) {
    final p = PosConfig.instance.profile;
    final receiptNo = sale['receipt_no'] as String;
    final total = (sale['total'] as num).toDouble();
    final sms =
        '${p.companyName}: Receipt $receiptNo, ${p.currency} ${_money.format(total)}. Thank you.';
    showSendReceiptSheet(
      context,
      receiptNo: receiptNo,
      buildPdf: () => _receiptBytes(sale),
      smsText: sms,
    );
  }

  Future<void> _viewReceipt(Map<String, dynamic> sale) async {
    final bytes = await _receiptBytes(sale);
    if (!mounted) return;
    await showReceiptPreview(
      context,
      bytes: bytes,
      receiptNo: sale['receipt_no'] as String,
    );
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  String _paymentSummary(Map<String, dynamic> sale) {
    final channel = sale['channel'] as String;
    final cur = PosConfig.instance.profile.currency;
    if (channel == 'split') {
      final legs = _splitPayments[sale['id'] as int] ?? const [];
      if (legs.isEmpty) return 'SPLIT';
      return legs
          .map(
            (l) =>
                '${l.channel.toUpperCase()} $cur ${_money.format(l.amount)}',
          )
          .join(' · ');
    }
    final method = ((sale['pay_method'] ?? '') as String).trim();
    final paid = (sale['cash_received'] as num).toDouble();
    final base = '${channel.toUpperCase()} $cur ${_money.format(paid)}';
    return method.isEmpty ? base : '$base · $method';
  }

  Future<void> _saleDetail(Map<String, dynamic> sale) async {
    final items = _saleItems[sale['id'] as int] ?? [];
    final cur = PosConfig.instance.profile.currency;
    final channel = sale['channel'] as String;
    await showDialog(
      context: context,
      builder: (ctx) => GlassDialog(
        width: 520,
        icon: FontAwesomeIcons.receipt,
        title: sale['receipt_no'] as String,
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _paymentSummary(sale),
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Collected: $cur ${_money.format(sale['total'] as num)} · '
                '${sale['operator']}',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 12),
              Text(
                'Products sold',
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final it in items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                it['name'] as String,
                                style: const TextStyle(color: Colors.white),
                              ),
                            ),
                            Text(
                              '${_money.format(it['qty'] as num)} × '
                              '$cur ${_money.format(it['unit_price'] as num)}',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (Session.instance.isManager && channel != 'loan')
            GlassDialogButton(
              label: 'Refund',
              icon: FontAwesomeIcons.rotateLeft,
              onPressed: () {
                Navigator.pop(ctx);
                _returnDialog(sale);
              },
            ),
          GlassDialogButton(
            label: 'Send',
            icon: FontAwesomeIcons.paperPlane,
            onPressed: () {
              Navigator.pop(ctx);
              _sendReceipt(sale);
            },
          ),
          GlassDialogButton(
            primary: true,
            label: 'View receipt',
            icon: FontAwesomeIcons.receipt,
            onPressed: () {
              Navigator.pop(ctx);
              _viewReceipt(sale);
            },
          ),
        ],
      ),
    );
  }

  Future<void> _returnDialog(Map<String, dynamic> sale) async {
    final d = await PosDatabase.instance.db;
    final saleId = sale['id'] as int;
    final currency = PosConfig.instance.profile.currency;

    final items = await d.rawQuery(
      '''
      SELECT si.id, si.product_id, si.name, si.qty, si.unit_price, si.unit_cost,
             COALESCE((SELECT SUM(ri.qty) FROM return_items ri
                       WHERE ri.sale_item_id = si.id), 0) AS returned
      FROM sale_items si WHERE si.sale_id = ?
      ''',
      [saleId],
    );

    final subtotal = items.fold<double>(
      0.0,
      (a, it) => a + (it['qty'] as num) * (it['unit_price'] as num),
    );
    final paid = (sale['total'] as num).toDouble();
    final ratio = subtotal > 0 ? paid / subtotal : 1.0;

    final ret = <int, double>{for (final it in items) it['id'] as int: 0.0};
    final reason = TextEditingController();
    var channel = sale['channel'] as String;
    if (channel == 'split' || channel == 'loan') channel = 'cash';

    double refundOf(Map<String, dynamic> it) =>
        ret[it['id'] as int]! * (it['unit_price'] as num).toDouble() * ratio;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final refundTotal =
              items.fold<double>(0.0, (a, it) => a + refundOf(it));
          return GlassDialog(
            width: 460,
            icon: FontAwesomeIcons.rotateLeft,
            title: 'Return · ${sale['receipt_no']}',
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final it in items)
                  _returnRow(it, ret, currency, ratio, setD),
                const SizedBox(height: 12),
                Text(
                  'Refund to',
                  style: GoogleFonts.poppins(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'cash', label: Text('Cash')),
                    ButtonSegment(value: 'card', label: Text('Card')),
                    ButtonSegment(value: 'mobile', label: Text('Mobile')),
                  ],
                  selected: {channel},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setD(() => channel = s.first),
                ),
                const SizedBox(height: 12),
                GlassField(controller: reason, label: 'Reason (optional)'),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Refund total',
                      style: GoogleFonts.poppins(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      '$currency ${_money.format(refundTotal)}',
                      style: GoogleFonts.poppins(
                        color: GlassLiquidTheme.accentOrange,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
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
                label: 'Refund & print credit note',
                icon: FontAwesomeIcons.rotateLeft,
                onPressed: () async {
                  if (refundTotal <= 0) {
                    _toast('Choose at least one item to return');
                    return;
                  }
                  Navigator.pop(ctx);
                  await _processReturn(
                    sale: sale,
                    items: items,
                    ret: ret,
                    ratio: ratio,
                    channel: channel,
                    reason: reason.text,
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _returnRow(
    Map<String, dynamic> it,
    Map<int, double> ret,
    String currency,
    double ratio,
    StateSetter setD,
  ) {
    final id = it['id'] as int;
    final sold = (it['qty'] as num).toDouble();
    final already = (it['returned'] as num).toDouble();
    final max = sold - already;
    final unit = (it['unit_price'] as num).toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  it['name'] as String,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  'sold ${_money.format(sold)}'
                  '${already > 0 ? ' · returned ${_money.format(already)}' : ''} · '
                  '$currency ${_money.format(unit * ratio)} ea',
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.remove_circle_outline, size: 20),
            color: Colors.white70,
            onPressed: ret[id]! <= 0
                ? null
                : () => setD(() => ret[id] = ret[id]! - 1),
          ),
          SizedBox(
            width: 28,
            child: Text(
              _money.format(ret[id]!),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add_circle_outline, size: 20),
            color: Colors.white70,
            onPressed: ret[id]! >= max
                ? null
                : () => setD(() => ret[id] = ret[id]! + 1),
          ),
        ],
      ),
    );
  }

  Future<void> _processReturn({
    required Map<String, dynamic> sale,
    required List<Map<String, dynamic>> items,
    required Map<int, double> ret,
    required double ratio,
    required String channel,
    required String reason,
  }) async {
    final d = await PosDatabase.instance.db;
    final s = Session.instance;
    final now = DateTime.now();
    final creditNo = await PosDatabase.instance.nextCreditNo();
    final receiptNo = sale['receipt_no'] as String;

    final returned = items.where((it) => ret[it['id'] as int]! > 0).toList();
    double refundTotal = 0;
    double costOfGoods = 0;
    final noteItems =
        <({String name, double qty, double unitPrice, double total})>[];

    await d.transaction((txn) async {
      final returnId = await txn.insert('returns', {
        'sale_id': sale['id'],
        'receipt_no': receiptNo,
        'credit_no': creditNo,
        'at': now.toIso8601String(),
        'operator': s.username,
        'channel': channel,
        'refund_total': 0,
        'reason': reason.trim(),
      });

      for (final it in returned) {
        final qty = ret[it['id'] as int]!;
        final unit = (it['unit_price'] as num).toDouble();
        final lineRefund = qty * unit * ratio;
        refundTotal += lineRefund;
        final unitCost = (it['unit_cost'] as num?)?.toDouble() ?? 0;

        await txn.insert('return_items', {
          'return_id': returnId,
          'sale_item_id': it['id'],
          'product_id': it['product_id'],
          'name': it['name'],
          'qty': qty,
          'unit_price': unit,
          'total': lineRefund,
        });

        final prodRows = await txn.query(
          'products',
          where: 'id = ?',
          whereArgs: [it['product_id']],
        );
        final buyCost = unitCost > 0
            ? unitCost
            : (prodRows.isEmpty
                ? 0.0
                : (prodRows.first['buying_cost'] as num).toDouble());
        costOfGoods += qty * buyCost;

        // Shelf restore only — books are reversed via Ledger.postReturn.
        await txn.rawUpdate(
          'UPDATE products SET stock_count = stock_count + ? WHERE id = ?',
          [qty, it['product_id']],
        );
        final lotId = await txn.insert('inventory_lots', {
          'product_id': it['product_id'],
          'lot_code': 'RET-$creditNo-${it['product_id']}',
          'qty_remaining': qty,
          'unit_cost': buyCost,
          'received_at': now.toIso8601String(),
          'expiry_date': null,
        });
        await txn.insert('stock_moves', {
          'product_id': it['product_id'],
          'flow': 'in',
          'volume': qty,
          'unit_cost': buyCost,
          'operator': s.username,
          'reason': 'return $creditNo',
          'at': now.toIso8601String(),
          'lot_id': lotId,
        });

        noteItems.add((
          name: it['name'] as String,
          qty: qty,
          unitPrice: unit * ratio,
          total: lineRefund,
        ));
      }

      await txn.update(
        'returns',
        {'refund_total': refundTotal},
        where: 'id = ?',
        whereArgs: [returnId],
      );

      await Ledger.postReturn(
        creditNo: creditNo,
        channel: channel,
        refundTotal: refundTotal,
        costOfGoods: costOfGoods,
        operator: s.username,
        at: now,
        executor: txn,
      );
    });

    await PosDatabase.instance.audit(
      s.username,
      'return',
      '$creditNo against $receiptNo refund=$refundTotal',
    );

    final bytes = await ReceiptService.buildCreditNote(
      creditNo: creditNo,
      receiptNo: receiptNo,
      at: now,
      operator: s.username,
      channel: channel,
      items: noteItems,
      refundTotal: refundTotal,
      reason: reason,
    );
    if (mounted) {
      await showReceiptPreview(context, bytes: bytes, receiptNo: creditNo);
      _toast('Refund $creditNo completed');
    }
    _load();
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
          : Column(
              children: [
                _takingsPanel(currency),
                const SizedBox(height: 12),
                Expanded(child: _salesList(currency)),
              ],
            ),
    );
  }

  Widget _takingsPanel(String currency) {
    final tally = <String, ({double total, int count})>{
      for (final ch in const ['cash', 'card', 'mobile', 'loan'])
        ch: (total: 0.0, count: 0),
    };
    void add(String ch, double amount, int count) {
      final prev = tally[ch] ?? (total: 0.0, count: 0);
      tally[ch] = (total: prev.total + amount, count: prev.count + count);
    }

    for (final s in _sales) {
      final ch = s['channel'] as String;
      if (ch == 'split') {
        final legs = _splitPayments[s['id'] as int] ?? const [];
        for (var i = 0; i < legs.length; i++) {
          add(legs[i].channel, legs[i].amount, i == 0 ? 1 : 0);
        }
      } else {
        add(ch, (s['total'] as num).toDouble(), 1);
      }
    }
    const meta = {
      'cash': ('Cash', FontAwesomeIcons.moneyBill, GlassLiquidTheme.accentGreen),
      'card': ('Card', FontAwesomeIcons.creditCard, GlassLiquidTheme.accentBlue),
      'mobile': (
        'Mobile',
        FontAwesomeIcons.mobileScreen,
        GlassLiquidTheme.accentPurple,
      ),
      'loan': (
        'Credit',
        FontAwesomeIcons.handHoldingDollar,
        GlassLiquidTheme.accentOrange,
      ),
    };
    return GlassPanel(
      child: Row(
        children: [
          for (final ch in const ['cash', 'card', 'mobile', 'loan'])
            Expanded(
              child: _takingsTile(
                label: meta[ch]!.$1,
                icon: meta[ch]!.$2,
                color: meta[ch]!.$3,
                amount: '$currency ${_money.format(tally[ch]!.total)}',
                count: tally[ch]!.count,
              ),
            ),
        ],
      ),
    );
  }

  Widget _takingsTile({
    required String label,
    required IconData icon,
    required Color color,
    required String amount,
    required int count,
  }) =>
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FaIcon(icon, size: 13, color: color),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              amount,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '$count ${count == 1 ? 'sale' : 'sales'}',
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
          ],
        ),
      );

  Widget _salesList(String currency) => ListView.builder(
        itemCount: _sales.length,
        itemBuilder: (_, i) {
          final s = _sales[i];
          final channel = s['channel'] as String;
          final orange = ((s['orange_lines'] as num?) ?? 0) > 0;
          final items = _saleItems[s['id'] as int] ?? const [];
          final productPreview = items
              .take(2)
              .map((it) => it['name'] as String)
              .join(', ');
          final more = items.length > 2 ? ' +${items.length - 2}' : '';
          return GlassListCard(
            icon: orange
                ? FontAwesomeIcons.triangleExclamation
                : switch (channel) {
                    'cash' => FontAwesomeIcons.moneyBill,
                    'card' => FontAwesomeIcons.creditCard,
                    'mobile' => FontAwesomeIcons.mobileScreen,
                    'split' => FontAwesomeIcons.codeBranch,
                    _ => FontAwesomeIcons.handHoldingDollar,
                  },
            iconColor: orange
                ? GlassLiquidTheme.accentOrange
                : switch (channel) {
                    'cash' => GlassLiquidTheme.accentGreen,
                    'card' => GlassLiquidTheme.accentBlue,
                    'mobile' => GlassLiquidTheme.accentPurple,
                    'split' => GlassLiquidTheme.accentTeal,
                    _ => GlassLiquidTheme.accentOrange,
                  },
            title:
                '${s['receipt_no']} · $currency ${_money.format(s['total'] as num)}'
                '${orange ? ' · ORANGE OVERRIDE' : ''}',
            subtitle:
                '${DateFormat('HH:mm').format(DateTime.parse(s['at'] as String))} · '
                '${s['operator']} · ${_paymentSummary(s)}'
                '${productPreview.isEmpty ? '' : '\n$productPreview$more'}',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (Session.instance.isManager && channel != 'loan')
                  IconButton(
                    tooltip: 'Return / refund',
                    icon: const Icon(Icons.keyboard_return),
                    onPressed: () => _returnDialog(s),
                  ),
                IconButton(
                  tooltip: 'Send by e-mail / SMS',
                  icon: const Icon(Icons.send),
                  onPressed: () => _sendReceipt(s),
                ),
                IconButton(
                  tooltip: 'View receipt',
                  icon: Icon(
                    Icons.receipt_long,
                    color: orange ? GlassLiquidTheme.accentOrange : null,
                  ),
                  onPressed: () => _viewReceipt(s),
                ),
              ],
            ),
            onTap: () => _saleDetail(s),
          );
        },
      );
}

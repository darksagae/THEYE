import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/ledger.dart';
import '../services/receipt_service.dart';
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
  // Tender legs of the day's split sales, keyed by sale id.
  Map<int, List<({String channel, double amount})>> _splitPayments = {};
  DateTime _day = DateTime.now();

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final dayStart = DateTime(_day.year, _day.month, _day.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    final rows = await d.query('sales',
        where: 'at >= ? AND at < ?',
        whereArgs: [dayStart.toIso8601String(), dayEnd.toIso8601String()],
        orderBy: 'at DESC');
    final pays = await d.rawQuery('''
      SELECT sp.sale_id, sp.channel, sp.amount FROM sale_payments sp
      JOIN sales s ON s.id = sp.sale_id
      WHERE s.at >= ? AND s.at < ?''',
        [dayStart.toIso8601String(), dayEnd.toIso8601String()]);
    final split = <int, List<({String channel, double amount})>>{};
    for (final p in pays) {
      (split[p['sale_id'] as int] ??= []).add((
        channel: p['channel'] as String,
        amount: (p['amount'] as num).toDouble(),
      ));
    }
    setState(() {
      _sales = rows;
      _splitPayments = split;
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Rebuild the receipt PDF for a past sale (used by reprint and by send).
  Future<Uint8List> _receiptBytes(Map<String, dynamic> sale) async {
    final d = await PosDatabase.instance.db;
    final items = await d.query('sale_items',
        where: 'sale_id = ?', whereArgs: [sale['id']]);
    final cart = [
      for (final it in items)
        CartItem(
            Product(
                id: it['product_id'] as int,
                name: it['name'] as String,
                buyingCost: 0,
                limitPrice: 0,
                retailPrice: (it['unit_price'] as num).toDouble(),
                batchNo: (it['batch_no'] ?? '') as String,
                expiryDate: it['expiry_date'] == null
                    ? null
                    : DateTime.tryParse(it['expiry_date'] as String)),
            (it['qty'] as num).toDouble())
    ];
    return ReceiptService.build(
      receiptNo: sale['receipt_no'] as String,
      at: DateTime.parse(sale['at'] as String),
      operator: sale['operator'] as String,
      channel: sale['channel'] as String,
      payMethod: (sale['pay_method'] ?? '') as String,
      items: cart,
      discount: (sale['discount'] as num?)?.toDouble() ?? 0,
      splitLines: _splitPayments[sale['id'] as int] ?? const [],
      subtotal: cart.fold<double>(0.0, (a, c) => a + c.total),
      total: (sale['total'] as num).toDouble(),
      cashReceived: (sale['cash_received'] as num).toDouble(),
      changeDue: (sale['change_due'] as num).toDouble(),
    );
  }

  /// Send a past receipt to the customer by e-mail, SMS or share.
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

  /// Rebuild any past receipt from what was banked and put it on screen. The
  /// print button lives inside the preview, so nothing goes to paper unasked.
  Future<void> _viewReceipt(Map<String, dynamic> sale) async {
    final bytes = await _receiptBytes(sale);
    if (!mounted) return;
    await showReceiptPreview(context,
        bytes: bytes, receiptNo: sale['receipt_no'] as String);
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// Return / refund some (or all) of a sale's items. The refund respects any
  /// discount on the original sale (a proportional share of what was paid),
  /// puts the goods back on the shelf and reverses the books.
  Future<void> _returnDialog(Map<String, dynamic> sale) async {
    final d = await PosDatabase.instance.db;
    final saleId = sale['id'] as int;
    final currency = PosConfig.instance.profile.currency;

    // Each line with the quantity sold and how much has already come back.
    final items = await d.rawQuery('''
      SELECT si.id, si.product_id, si.name, si.qty, si.unit_price,
             COALESCE((SELECT SUM(ri.qty) FROM return_items ri
                       WHERE ri.sale_item_id = si.id), 0) AS returned
      FROM sale_items si WHERE si.sale_id = ?''', [saleId]);

    // Undiscounted line value vs what was actually paid → the refund ratio, so
    // a discounted sale refunds the discounted price, not the sticker price.
    final subtotal = items.fold<double>(
        0.0, (a, it) => a + (it['qty'] as num) * (it['unit_price'] as num));
    final paid = (sale['total'] as num).toDouble();
    final ratio = subtotal > 0 ? paid / subtotal : 1.0;

    final ret = <int, double>{for (final it in items) it['id'] as int: 0.0};
    final reason = TextEditingController();
    var channel = sale['channel'] as String;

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
                  Text('Refund to',
                      style: GoogleFonts.poppins(
                          color: Colors.white, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'cash', label: Text('Cash')),
                      ButtonSegment(value: 'card', label: Text('Card')),
                      ButtonSegment(value: 'mobile', label: Text('Mobile')),
                    ],
                    selected: {channel == 'loan' ? 'cash' : channel},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => setD(() => channel = s.first),
                  ),
                  const SizedBox(height: 12),
                  GlassField(controller: reason, label: 'Reason (optional)'),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Refund total',
                          style: GoogleFonts.poppins(
                              color: Colors.white,
                              fontWeight: FontWeight.w600)),
                      Text('$currency ${_money.format(refundTotal)}',
                          style: GoogleFonts.poppins(
                              color: GlassLiquidTheme.accentOrange,
                              fontSize: 16,
                              fontWeight: FontWeight.bold)),
                    ],
                  ),
                ]),
            actions: [
              GlassDialogButton(
                  label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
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
                    channel: channel == 'loan' ? 'cash' : channel,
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

  /// One returnable line: name, how much is left to return, and a stepper.
  Widget _returnRow(Map<String, dynamic> it, Map<int, double> ret,
      String currency, double ratio, StateSetter setD) {
    final id = it['id'] as int;
    final sold = (it['qty'] as num).toDouble();
    final already = (it['returned'] as num).toDouble();
    final max = sold - already;
    final unit = (it['unit_price'] as num).toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(it['name'] as String,
                style: const TextStyle(
                    color: Colors.white, fontWeight: FontWeight.w500)),
            Text(
                'sold ${_money.format(sold)}'
                '${already > 0 ? ' · returned ${_money.format(already)}' : ''} · '
                '$currency ${_money.format(unit * ratio)} ea',
                style: const TextStyle(color: Colors.white54, fontSize: 11)),
          ]),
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
          child: Text(_money.format(ret[id]!),
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.bold)),
        ),
        IconButton(
          icon: const Icon(Icons.add_circle_outline, size: 20),
          color: Colors.white70,
          onPressed: ret[id]! >= max
              ? null
              : () => setD(() => ret[id] = ret[id]! + 1),
        ),
      ]),
    );
  }

  /// Commit the return: record it, restock the goods, reverse the books and
  /// print a credit note.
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

    final returnId = await d.insert('returns', {
      'sale_id': sale['id'],
      'receipt_no': receiptNo,
      'credit_no': creditNo,
      'at': now.toIso8601String(),
      'operator': s.username,
      'channel': channel,
      'refund_total': 0, // patched below once totals are known
      'reason': reason.trim(),
    });

    for (final it in returned) {
      final qty = ret[it['id'] as int]!;
      final unit = (it['unit_price'] as num).toDouble();
      final lineRefund = qty * unit * ratio;
      refundTotal += lineRefund;

      await d.insert('return_items', {
        'return_id': returnId,
        'sale_item_id': it['id'],
        'product_id': it['product_id'],
        'name': it['name'],
        'qty': qty,
        'unit_price': unit,
        'total': lineRefund,
      });

      // Goods back on the shelf — pack lines store stock_units separately from
      // cart qty so returns restore the same units the sale removed.
      final soldQty = (it['qty'] as num).toDouble();
      final lineStockUnits = (it['stock_units'] as num?)?.toDouble() ?? 0;
      final unitsPerSold =
          soldQty > 0 && lineStockUnits > 0 ? lineStockUnits / soldQty : 1.0;
      final restoreQty = qty * unitsPerSold;
      await d.rawUpdate(
          'UPDATE products SET stock_count = stock_count + ? WHERE id = ?',
          [restoreQty, it['product_id']]);
      // Cost basis for the ledger reversal — current buying cost of the item.
      final pc = await d.query('products',
          columns: ['buying_cost'],
          where: 'id = ?',
          whereArgs: [it['product_id']]);
      final buyCost =
          pc.isEmpty ? 0.0 : (pc.first['buying_cost'] as num).toDouble();
      costOfGoods += restoreQty * buyCost;

      await d.insert('stock_moves', {
        'product_id': it['product_id'],
        'flow': 'in',
        'volume': restoreQty,
        'unit_cost': buyCost,
        'operator': s.username,
        'reason': 'return $creditNo',
        'at': now.toIso8601String(),
      });

      noteItems.add((
        name: it['name'] as String,
        qty: qty,
        unitPrice: unit * ratio,
        total: lineRefund,
      ));
    }

    await d.update('returns', {'refund_total': refundTotal},
        where: 'id = ?', whereArgs: [returnId]);

    await Ledger.postReturn(
      creditNo: creditNo,
      channel: channel,
      refundTotal: refundTotal,
      costOfGoods: costOfGoods,
      operator: s.username,
      at: now,
    );
    await PosDatabase.instance.audit(
        s.username, 'return', '$creditNo against $receiptNo refund=$refundTotal');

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
    }
    if (mounted) _toast('Refund $creditNo completed');
    _load();
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
        context: context,
        firstDate: DateTime(2024),
        lastDate: DateTime.now(),
        initialDate: _day);
    if (picked != null) {
      setState(() => _day = picked);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = PosConfig.instance.profile.currency;
    final total =
        _sales.fold(0.0, (a, s) => a + (s['total'] as num).toDouble());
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
          : Column(children: [
              _takingsPanel(currency),
              const SizedBox(height: 12),
              Expanded(child: _salesList(currency)),
            ]),
    );
  }

  /// Daily takings reconciliation — how the day's money splits across cash,
  /// card, mobile money and credit, so the operator can count the drawer and
  /// tie the electronic settlements back to the till.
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
        // A split sale counts once, but its money splits across the buckets it
        // actually touched.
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
      'mobile':
          ('Mobile', FontAwesomeIcons.mobileScreen, GlassLiquidTheme.accentPurple),
      'loan': (
        'Credit',
        FontAwesomeIcons.handHoldingDollar,
        GlassLiquidTheme.accentOrange
      ),
    };
    return GlassPanel(
      child: Row(children: [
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
      ]),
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
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            FaIcon(icon, size: 13, color: color),
            const SizedBox(width: 6),
            Text(label,
                style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
          ]),
          const SizedBox(height: 6),
          Text(amount,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.bold)),
          Text('$count ${count == 1 ? 'sale' : 'sales'}',
              style: const TextStyle(color: Colors.white38, fontSize: 11)),
        ]),
      );

  Widget _salesList(String currency) => ListView.builder(
              itemCount: _sales.length,
              itemBuilder: (_, i) {
                final s = _sales[i];
                final channel = s['channel'] as String;
                return GlassListCard(
                  icon: switch (channel) {
                    'cash' => FontAwesomeIcons.moneyBill,
                    'card' => FontAwesomeIcons.creditCard,
                    'mobile' => FontAwesomeIcons.mobileScreen,
                    'split' => FontAwesomeIcons.codeBranch,
                    _ => FontAwesomeIcons.handHoldingDollar,
                  },
                  iconColor: switch (channel) {
                    'cash' => GlassLiquidTheme.accentGreen,
                    'card' => GlassLiquidTheme.accentBlue,
                    'mobile' => GlassLiquidTheme.accentPurple,
                    'split' => GlassLiquidTheme.accentTeal,
                    _ => GlassLiquidTheme.accentOrange,
                  },
                  title:
                      '${s['receipt_no']} · $currency ${_money.format(s['total'] as num)}',
                  subtitle:
                      '${DateFormat('HH:mm').format(DateTime.parse(s['at'] as String))} · ${s['operator']} · '
                      '${channel.toUpperCase()}${((s['pay_method'] ?? '') as String).isEmpty ? '' : ' · ${s['pay_method']}'}',
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    // Returns are a manager control and only apply to a sale
                    // that took real money (credit sales settle differently).
                    if (Session.instance.isManager && channel != 'loan')
                      IconButton(
                          tooltip: 'Return / refund',
                          icon: const Icon(Icons.keyboard_return),
                          onPressed: () => _returnDialog(s)),
                    IconButton(
                        tooltip: 'Send by e-mail / SMS',
                        icon: const Icon(Icons.send),
                        onPressed: () => _sendReceipt(s)),
                    IconButton(
                        tooltip: 'View receipt',
                        icon: const Icon(Icons.receipt_long),
                        onPressed: () => _viewReceipt(s)),
                  ]),
                );
              },
            );
}

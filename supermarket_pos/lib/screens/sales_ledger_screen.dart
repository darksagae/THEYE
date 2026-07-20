import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/receipt_service.dart';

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
    final rows = await d.query('sales',
        where: 'at >= ? AND at < ?',
        whereArgs: [
          dayStart.toIso8601String(),
          dayStart.add(const Duration(days: 1)).toIso8601String()
        ],
        orderBy: 'at DESC');
    setState(() => _sales = rows);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _reprint(Map<String, dynamic> sale) async {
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
                retailPrice: (it['unit_price'] as num).toDouble()),
            (it['qty'] as num).toDouble())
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
    await ReceiptService.print(bytes);
  }

  @override
  Widget build(BuildContext context) {
    final total =
        _sales.fold(0.0, (a, s) => a + (s['total'] as num).toDouble());
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Sales Ledger — ${DateFormat('EEE dd MMM yyyy').format(_day)}',
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.event),
            label: const Text('Pick day'),
            onPressed: () async {
              final picked = await showDatePicker(
                  context: context,
                  firstDate: DateTime(2024),
                  lastDate: DateTime.now(),
                  initialDate: _day);
              if (picked != null) {
                setState(() => _day = picked);
                _load();
              }
            },
          ),
          const Spacer(),
          Text(
              'Day total: ${PosConfig.instance.profile.currency} ${_money.format(total)}',
              style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.greenAccent)),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.builder(
            itemCount: _sales.length,
            itemBuilder: (_, i) {
              final s = _sales[i];
              return Card(
                child: ListTile(
                  leading: Icon(switch (s['channel'] as String) {
                    'cash' => Icons.payments,
                    'mobile' => Icons.phone_iphone,
                    _ => Icons.credit_score,
                  }),
                  title: Text(
                      '${s['receipt_no']} · ${PosConfig.instance.profile.currency} ${_money.format(s['total'] as num)}'),
                  subtitle: Text(
                      '${DateFormat('HH:mm').format(DateTime.parse(s['at'] as String))} · ${s['operator']} · ${(s['channel'] as String).toUpperCase()}'),
                  trailing: IconButton(
                      tooltip: 'Reprint receipt',
                      icon: const Icon(Icons.print),
                      onPressed: () => _reprint(s)),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

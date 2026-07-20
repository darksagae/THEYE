import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';

/// Loans exist only because a customer bought on credit at the POS terminal.
/// This screen tracks who has paid and what remains — loans are never
/// created here.
class LoansScreen extends StatefulWidget {
  const LoansScreen({super.key});

  @override
  State<LoansScreen> createState() => _LoansScreenState();
}

class _LoansScreenState extends State<LoansScreen> {
  final _money = NumberFormat('#,##0');
  List<Map<String, dynamic>> _loans = [];
  bool _showCleared = false;

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final rows = await d.rawQuery('''
      SELECT l.*, s.receipt_no FROM loans l
      JOIN sales s ON s.id = l.sale_id
      ${_showCleared ? '' : "WHERE l.status = 'open'"}
      ORDER BY l.at DESC''');
    setState(() => _loans = rows);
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
      builder: (ctx) => AlertDialog(
        title: Text('Payment from ${loan['customer_name']}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
              'Outstanding: ${PosConfig.instance.profile.currency} ${_money.format(loan['balance'] as num)}'),
          const SizedBox(height: 10),
          TextField(
              controller: amount,
              keyboardType: TextInputType.number,
              autofocus: true,
              decoration: const InputDecoration(
                  labelText: 'Amount paid', border: OutlineInputBorder())),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final a = double.tryParse(amount.text.replaceAll(',', '')) ?? 0;
              if (a <= 0) return;
              final d = await PosDatabase.instance.db;
              final newBalance =
                  ((loan['balance'] as num).toDouble() - a).clamp(0, double.infinity);
              await d.insert('loan_payments', {
                'loan_id': loan['id'],
                'amount': a,
                'operator': Session.instance.username,
                'at': DateTime.now().toIso8601String(),
              });
              await d.update(
                  'loans',
                  {
                    'balance': newBalance,
                    'status': newBalance <= 0 ? 'cleared' : 'open',
                  },
                  where: 'id = ?',
                  whereArgs: [loan['id']]);
              await PosDatabase.instance.audit(Session.instance.username,
                  'loan_payment', '${loan['customer_name']} paid $a');
              if (ctx.mounted) Navigator.pop(ctx);
              _load();
            },
            child: const Text('Record payment'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final outstanding =
        _loans.fold(0.0, (a, l) => a + (l['balance'] as num).toDouble());
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('Loans & Credit',
              style:
                  TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const Spacer(),
          FilterChip(
              label: const Text('Show cleared'),
              selected: _showCleared,
              onSelected: (v) {
                setState(() => _showCleared = v);
                _load();
              }),
          const SizedBox(width: 12),
          Text(
              'Outstanding: ${PosConfig.instance.profile.currency} ${_money.format(outstanding)}',
              style: const TextStyle(
                  fontWeight: FontWeight.bold, color: Colors.orangeAccent)),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.builder(
            itemCount: _loans.length,
            itemBuilder: (_, i) {
              final l = _loans[i];
              final cleared = l['status'] == 'cleared';
              final overdue = !cleared &&
                  DateTime.parse(l['pledged_date'] as String)
                      .isBefore(DateTime.now());
              return Card(
                child: ListTile(
                  leading: Icon(
                      cleared ? Icons.task_alt : Icons.hourglass_bottom,
                      color: cleared
                          ? Colors.greenAccent
                          : (overdue ? Colors.redAccent : Colors.orangeAccent)),
                  title: Text('${l['customer_name']} · ${l['contact']}'),
                  subtitle: Text(
                      'Sale ${l['receipt_no']} · paid ${_money.format(l['cash_paid'] as num)} · '
                      'pledged ${DateFormat('dd MMM yyyy').format(DateTime.parse(l['pledged_date'] as String))}'
                      '${overdue ? ' · OVERDUE' : ''}'),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(
                        '${PosConfig.instance.profile.currency} ${_money.format(l['balance'] as num)}',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: cleared
                                ? Colors.greenAccent
                                : Colors.orangeAccent)),
                    if (!cleared)
                      IconButton(
                          tooltip: 'Record payment',
                          icon: const Icon(Icons.attach_money),
                          onPressed: () => _recordPayment(l)),
                  ]),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  final _money = NumberFormat('#,##0');
  List<Map<String, dynamic>> _rows = [];

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final rows =
        await d.query('expenses', orderBy: 'at DESC', limit: 300);
    setState(() => _rows = rows);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _add() async {
    final desc = TextEditingController();
    final amount = TextEditingController();
    final category = TextEditingController(text: 'general');
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add expense'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: desc,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Description')),
          TextField(
              controller: category,
              decoration: const InputDecoration(labelText: 'Category')),
          TextField(
              controller: amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Amount (shs)')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final a = double.tryParse(amount.text.replaceAll(',', '')) ?? 0;
              if (desc.text.trim().isEmpty || a <= 0) return;
              final d = await PosDatabase.instance.db;
              await d.insert('expenses', {
                'description': desc.text.trim(),
                'category': category.text.trim(),
                'amount': a,
                'operator': Session.instance.username,
                'at': DateTime.now().toIso8601String(),
              });
              await PosDatabase.instance.audit(
                  Session.instance.username, 'expense', '${desc.text} $a');
              if (ctx.mounted) Navigator.pop(ctx);
              _load();
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _rows.fold(0.0, (a, r) => a + (r['amount'] as num).toDouble());
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('Expenses',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const Spacer(),
          Text(
              'Total: ${PosConfig.instance.profile.currency} ${_money.format(total)}',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(width: 12),
          FilledButton.icon(
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: const Text('Add expense')),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.builder(
            itemCount: _rows.length,
            itemBuilder: (_, i) {
              final r = _rows[i];
              return Card(
                child: ListTile(
                  title: Text(r['description'] as String),
                  subtitle: Text(
                      '${DateFormat('dd MMM HH:mm').format(DateTime.parse(r['at'] as String))} · ${r['category']} · ${r['operator']}'),
                  trailing: Text(
                      '${PosConfig.instance.profile.currency} ${_money.format(r['amount'] as num)}',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

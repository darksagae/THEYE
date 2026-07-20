import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/receipt_service.dart';

/// Commodity catalog + replenishment ledger (manager only).
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen>
    with SingleTickerProviderStateMixin {
  final _money = NumberFormat('#,##0');
  late final TabController _tabs = TabController(length: 2, vsync: this);
  List<Product> _products = [];
  List<Map<String, dynamic>> _moves = [];
  String _filter = '';

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final rows = await d.query('products',
        where: _filter.isEmpty ? 'active = 1' : 'active = 1 AND name LIKE ?',
        whereArgs: _filter.isEmpty ? null : ['%$_filter%'],
        orderBy: 'name');
    final moves = await d.rawQuery('''
      SELECT m.*, p.name AS product_name FROM stock_moves m
      JOIN products p ON p.id = m.product_id
      ORDER BY m.at DESC LIMIT 300''');
    setState(() {
      _products = rows.map(Product.fromRow).toList();
      _moves = moves;
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _productDialog({Product? existing}) async {
    final p = existing ??
        Product(
            name: '',
            buyingCost: 0,
            limitPrice: 0,
            retailPrice: 0,
            lowStockThreshold: PosConfig
                .instance.profile.defaultLowStockThreshold
                .toDouble());
    final name = TextEditingController(text: p.name);
    final category = TextEditingController(text: p.category);
    final buying = TextEditingController(
        text: existing == null ? '' : p.buyingCost.toString());
    final limit = TextEditingController(
        text: existing == null ? '' : p.limitPrice.toString());
    final retail = TextEditingController(
        text: existing == null ? '' : p.retailPrice.toString());
    final stock = TextEditingController(
        text: existing == null ? '' : p.stockCount.toString());
    final threshold =
        TextEditingController(text: p.lowStockThreshold.toString());
    final barcode = TextEditingController(text: p.barcode ?? '');
    final batch = TextEditingController(text: p.batchNo);
    DateTime? expiry = p.expiryDate;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null ? 'Add medicine' : 'Edit medicine'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(
                    controller: name,
                    decoration:
                        const InputDecoration(labelText: 'Medicine name')),
                TextField(
                    controller: batch,
                    decoration: const InputDecoration(labelText: 'Batch number')),
                TextField(
                    controller: category,
                    decoration: const InputDecoration(labelText: 'Category')),
                TextField(
                    controller: buying,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Stocked buying cost (shs)')),
                TextField(
                    controller: limit,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Limit price (shs)')),
                TextField(
                    controller: retail,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Retail sale price (shs)')),
                if (existing == null)
                  TextField(
                      controller: stock,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Initial stock count')),
                TextField(
                    controller: threshold,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Low stock threshold (default 5)')),
                if (PosConfig.instance.profile.barcodeScanner ||
                    PosConfig.instance.profile.barcodeLabelPrinter)
                  TextField(
                      controller: barcode,
                      decoration: const InputDecoration(
                          labelText: 'Barcode (scan or type)')),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.event),
                    label: Text(expiry == null
                        ? 'Expiry date (required)'
                        : DateFormat('dd MMM yyyy').format(expiry!)),
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        firstDate: DateTime.now(),
                        lastDate:
                            DateTime.now().add(const Duration(days: 3650)),
                        initialDate:
                            expiry ?? DateTime.now().add(const Duration(days: 365)),
                      );
                      if (picked != null) setD(() => expiry = picked);
                    },
                  ),
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                p
                  ..name = name.text
                  ..category = category.text
                  ..buyingCost =
                      double.tryParse(buying.text.replaceAll(',', '')) ?? 0
                  ..limitPrice =
                      double.tryParse(limit.text.replaceAll(',', '')) ?? 0
                  ..retailPrice =
                      double.tryParse(retail.text.replaceAll(',', '')) ?? 0
                  ..lowStockThreshold =
                      double.tryParse(threshold.text) ??
                          PosConfig.instance.profile.defaultLowStockThreshold
                              .toDouble()
                  ..barcode =
                      barcode.text.trim().isEmpty ? null : barcode.text.trim()
                  ..batchNo = batch.text.trim()
                  ..expiryDate = expiry;
                final err = p.validate();
                if (err != null) {
                  ScaffoldMessenger.of(ctx)
                      .showSnackBar(SnackBar(content: Text(err)));
                  return;
                }
                final d = await PosDatabase.instance.db;
                final s = Session.instance;
                if (existing == null) {
                  p.stockCount =
                      double.tryParse(stock.text.replaceAll(',', '')) ?? 0;
                  final row = p.toRow()
                    ..['active'] = 1
                    ..['created_at'] = DateTime.now().toIso8601String();
                  final id = await d.insert('products', row);
                  if (p.stockCount > 0) {
                    await d.insert('stock_moves', {
                      'product_id': id,
                      'flow': 'in',
                      'volume': p.stockCount,
                      'unit_cost': p.buyingCost,
                      'operator': s.username,
                      'reason': 'initial stock',
                      'at': DateTime.now().toIso8601String(),
                    });
                  }
                  await PosDatabase.instance
                      .audit(s.username, 'product_add', p.name);
                } else {
                  await d.update('products', p.toRow(),
                      where: 'id = ?', whereArgs: [p.id]);
                  await PosDatabase.instance
                      .audit(s.username, 'product_edit', p.name);
                }
                if (ctx.mounted) Navigator.pop(ctx);
                _load();
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _restock(Product p) async {
    final volume = TextEditingController();
    final cost = TextEditingController(text: p.buyingCost.toString());
    final reason = TextEditingController(text: 'restock');
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Restock ${p.name}'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: volume,
              keyboardType: TextInputType.number,
              decoration:
                  const InputDecoration(labelText: 'Volume added')),
          TextField(
              controller: cost,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  labelText: 'Unit buying cost (shs)')),
          TextField(
              controller: reason,
              decoration: const InputDecoration(labelText: 'Flow reason')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final v = double.tryParse(volume.text.replaceAll(',', '')) ?? 0;
              if (v <= 0) return;
              final d = await PosDatabase.instance.db;
              await d.rawUpdate(
                  'UPDATE products SET stock_count = stock_count + ?, buying_cost = ? WHERE id = ?',
                  [v, double.tryParse(cost.text) ?? p.buyingCost, p.id]);
              await d.insert('stock_moves', {
                'product_id': p.id,
                'flow': 'in',
                'volume': v,
                'unit_cost': double.tryParse(cost.text) ?? p.buyingCost,
                'operator': Session.instance.username,
                'reason':
                    reason.text.trim().isEmpty ? 'restock' : reason.text.trim(),
                'at': DateTime.now().toIso8601String(),
              });
              await PosDatabase.instance.audit(
                  Session.instance.username, 'restock', '${p.name} +$v');
              if (ctx.mounted) Navigator.pop(ctx);
              _load();
            },
            child: const Text('Restock'),
          ),
        ],
      ),
    );
  }

  Future<void> _addTag(Product p) async {
    final tag = TextEditingController(text: p.tag);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Tag ${p.name}'),
        content: TextField(
            controller: tag,
            decoration: const InputDecoration(
                labelText: 'Tag', hintText: 'e.g. fertilizer, seasonal')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final d = await PosDatabase.instance.db;
              await d.update('products', {'tag': tag.text.trim()},
                  where: 'id = ?', whereArgs: [p.id]);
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
    final hasPrinter = PosConfig.instance.profile.barcodeLabelPrinter;
    return Column(children: [
      Material(
        child: TabBar(controller: _tabs, tabs: const [
          Tab(text: 'Medicine Catalog'),
          Tab(text: 'Replenishment Ledger'),
        ]),
      ),
      Expanded(
        child: TabBarView(controller: _tabs, children: [
          // --- Catalog ---
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    onChanged: (v) {
                      _filter = v;
                      _load();
                    },
                    decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Filter medicines…',
                        border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                    onPressed: () => _productDialog(),
                    icon: const Icon(Icons.add),
                    label: const Text('Add product')),
              ]),
              const SizedBox(height: 10),
              Expanded(
                child: ListView.builder(
                  itemCount: _products.length,
                  itemBuilder: (_, i) {
                    final p = _products[i];
                    return Card(
                      child: ListTile(
                        title: Row(children: [
                          Flexible(
                              child: Text(p.name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold))),
                          if (p.tag.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Chip(
                                label: Text(p.tag,
                                    style: const TextStyle(fontSize: 10)),
                                visualDensity: VisualDensity.compact),
                          ],
                          if (p.lowStock) ...[
                            const SizedBox(width: 8),
                            const Chip(
                                label: Text('LOW',
                                    style: TextStyle(fontSize: 10)),
                                backgroundColor: Colors.orange,
                                visualDensity: VisualDensity.compact),
                          ],
                          if (p.expired) ...[
                            const SizedBox(width: 8),
                            const Chip(
                                label: Text('EXPIRED',
                                    style: TextStyle(fontSize: 10)),
                                backgroundColor: Colors.red,
                                visualDensity: VisualDensity.compact),
                          ],
                        ]),
                        subtitle: Text(
                            'Buy ${_money.format(p.buyingCost)} · Limit ${_money.format(p.limitPrice)} · '
                            'Retail ${_money.format(p.retailPrice)} · Stock ${_money.format(p.stockCount)}'
                            '${p.expiryDate != null ? ' · Exp ${DateFormat('dd/MM/yy').format(p.expiryDate!)}' : ''}'),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(
                              tooltip: 'Restock',
                              icon: const Icon(Icons.add_box),
                              onPressed: () => _restock(p)),
                          if (hasPrinter)
                            IconButton(
                                tooltip: 'Print label',
                                icon: const Icon(Icons.qr_code_2),
                                onPressed: () async {
                                  final bytes =
                                      await ReceiptService.productLabel(p);
                                  await Printing.layoutPdf(
                                      onLayout: (_) => bytes);
                                }),
                          IconButton(
                              tooltip: 'Add tag',
                              icon: const Icon(Icons.sell),
                              onPressed: () => _addTag(p)),
                          IconButton(
                              tooltip: 'Edit',
                              icon: const Icon(Icons.edit),
                              onPressed: () => _productDialog(existing: p)),
                        ]),
                      ),
                    );
                  },
                ),
              ),
            ]),
          ),
          // --- Replenishment ledger ---
          ListView(
            padding: const EdgeInsets.all(12),
            children: [
              DataTable(
                columns: const [
                  DataColumn(label: Text('Date & time')),
                  DataColumn(label: Text('Medicine')),
                  DataColumn(label: Text('Flow')),
                  DataColumn(label: Text('Volume')),
                  DataColumn(label: Text('Unit buying cost')),
                  DataColumn(label: Text('Operator')),
                  DataColumn(label: Text('Flow reason')),
                ],
                rows: [
                  for (final m in _moves)
                    DataRow(cells: [
                      DataCell(Text(DateFormat('dd/MM/yy HH:mm').format(
                          DateTime.parse(m['at'] as String)))),
                      DataCell(Text(m['product_name'] as String)),
                      DataCell(Text((m['flow'] as String).toUpperCase(),
                          style: TextStyle(
                              color: m['flow'] == 'in'
                                  ? Colors.greenAccent
                                  : Colors.orangeAccent))),
                      DataCell(
                          Text(_money.format((m['volume'] as num)))),
                      DataCell(
                          Text(_money.format((m['unit_cost'] as num)))),
                      DataCell(Text(m['operator'] as String)),
                      DataCell(Text(m['reason'] as String)),
                    ]),
                ],
              ),
            ],
          ),
        ]),
      ),
    ]);
  }
}

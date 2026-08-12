import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/ledger.dart';
import '../services/receipt_service.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';

/// The reorder workflow: turn low stock into purchase orders, print/send them
/// to suppliers, then receive the goods (which restocks and funds the books).
class PurchaseOrdersScreen extends StatefulWidget {
  const PurchaseOrdersScreen({super.key});

  @override
  State<PurchaseOrdersScreen> createState() => _PurchaseOrdersScreenState();
}

class _PurchaseOrdersScreenState extends State<PurchaseOrdersScreen> {
  final _money = NumberFormat('#,##0');
  List<Product> _lowStock = [];
  List<Map<String, dynamic>> _pos = [];

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final low = await d.query('products',
        where: 'active = 1 AND stock_count <= low_stock_threshold',
        orderBy: 'supplier, name');
    final pos =
        await d.query('purchase_orders', orderBy: 'at DESC', limit: 200);
    if (!mounted) return;
    setState(() {
      _lowStock = low.map(Product.fromRow).toList();
      _pos = pos;
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _newPo() async {
    if (_lowStock.isEmpty) {
      _toast('Nothing is low on stock right now');
      return;
    }
    final supplier = TextEditingController(
        text: _lowStock.firstWhere((p) => p.supplier.isNotEmpty,
            orElse: () => _lowStock.first).supplier);
    final note = TextEditingController();
    final qty = {
      for (final p in _lowStock)
        p.id!: TextEditingController(
            text: _money.format(p.suggestedReorderQty))
    };
    final selected = {for (final p in _lowStock) p.id!};
    final cur = PosConfig.instance.profile.currency;

    double amt(Product p) =>
        (double.tryParse(qty[p.id!]!.text.replaceAll(',', '')) ?? 0);

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final total = _lowStock
              .where((p) => selected.contains(p.id))
              .fold<double>(0, (a, p) => a + amt(p) * p.buyingCost);
          return GlassDialog(
            width: 560,
            icon: FontAwesomeIcons.fileInvoice,
            title: 'New purchase order',
            content: SizedBox(
              width: 520,
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GlassField(controller: supplier, label: 'Supplier'),
                    const SizedBox(height: 10),
                    Text('Low-stock items',
                        style: GoogleFonts.poppins(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 13)),
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 260,
                      child: ListView(
                        children: [
                          for (final p in _lowStock)
                            Row(children: [
                              Checkbox(
                                value: selected.contains(p.id),
                                onChanged: (v) => setD(() => v == true
                                    ? selected.add(p.id!)
                                    : selected.remove(p.id!)),
                              ),
                              Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(p.name,
                                          style: const TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w500)),
                                      Text(
                                          'stock ${_money.format(p.stockCount)} · '
                                          '${p.supplier.isEmpty ? 'no supplier' : p.supplier}',
                                          style: const TextStyle(
                                              color: Colors.white54,
                                              fontSize: 11)),
                                    ]),
                              ),
                              SizedBox(
                                width: 74,
                                child: TextField(
                                  controller: qty[p.id!],
                                  keyboardType: TextInputType.number,
                                  textAlign: TextAlign.center,
                                  onChanged: (_) => setD(() {}),
                                  decoration: const InputDecoration(
                                      isDense: true,
                                      labelText: 'Qty',
                                      border: OutlineInputBorder()),
                                ),
                              ),
                            ]),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    GlassField(controller: note, label: 'Note (optional)'),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Order cost',
                            style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w600)),
                        Text('$cur ${_money.format(total)}',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ]),
            ),
            actions: [
              GlassDialogButton(
                  label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
              GlassDialogButton(
                primary: true,
                label: 'Create PO',
                icon: FontAwesomeIcons.filePen,
                onPressed: () async {
                  final chosen = _lowStock
                      .where((p) => selected.contains(p.id) && amt(p) > 0)
                      .toList();
                  if (chosen.isEmpty) {
                    _toast('Select at least one item with a quantity');
                    return;
                  }
                  await _createPo(
                    supplier: supplier.text.trim(),
                    note: note.text.trim(),
                    lines: {for (final p in chosen) p: amt(p)},
                  );
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _createPo({
    required String supplier,
    required String note,
    required Map<Product, double> lines,
  }) async {
    final d = await PosDatabase.instance.db;
    final poNo = await PosDatabase.instance.nextPoNo();
    final total =
        lines.entries.fold<double>(0, (a, e) => a + e.value * e.key.buyingCost);
    final poId = await d.insert('purchase_orders', {
      'po_no': poNo,
      'supplier': supplier,
      'at': DateTime.now().toIso8601String(),
      'operator': Session.instance.username,
      'status': 'draft',
      'total_cost': total,
      'note': note,
    });
    for (final e in lines.entries) {
      await d.insert('purchase_order_items', {
        'po_id': poId,
        'product_id': e.key.id,
        'name': e.key.name,
        'qty': e.value,
        'unit_cost': e.key.buyingCost,
        'total': e.value * e.key.buyingCost,
      });
    }
    await PosDatabase.instance
        .audit(Session.instance.username, 'po_create', '$poNo $supplier');
    _toast('Purchase order $poNo created');
    _load();
  }

  Future<List<Map<String, dynamic>>> _items(int poId) async {
    final d = await PosDatabase.instance.db;
    return d.query('purchase_order_items',
        where: 'po_id = ?', whereArgs: [poId]);
  }

  Future<void> _print(Map<String, dynamic> po) async {
    final items = await _items(po['id'] as int);
    final bytes = await ReceiptService.buildPurchaseOrder(
      poNo: po['po_no'] as String,
      supplier: po['supplier'] as String,
      at: DateTime.parse(po['at'] as String),
      operator: po['operator'] as String,
      items: [
        for (final it in items)
          (
            name: it['name'] as String,
            qty: (it['qty'] as num).toDouble(),
            unitCost: (it['unit_cost'] as num).toDouble(),
            total: (it['total'] as num).toDouble(),
          )
      ],
      totalCost: (po['total_cost'] as num).toDouble(),
      note: (po['note'] ?? '') as String,
    );
    await Printing.layoutPdf(onLayout: (_) => bytes);
  }

  Future<void> _markSent(Map<String, dynamic> po) async {
    final d = await PosDatabase.instance.db;
    await d.update('purchase_orders', {'status': 'sent'},
        where: 'id = ?', whereArgs: [po['id']]);
    await PosDatabase.instance
        .audit(Session.instance.username, 'po_sent', po['po_no'] as String);
    _load();
  }

  /// Receiving a PO: the goods land on the shelf, a stock move is logged and
  /// the Inventory account is funded — the same path as a manual restock.
  Future<void> _receive(Map<String, dynamic> po) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.boxOpen,
        title: 'Receive ${po['po_no']}?',
        content: const Text(
            'This adds every ordered quantity back into stock and posts the '
            'cost to the books. Do this when the delivery arrives.',
            style: TextStyle(color: Colors.white70)),
        actions: [
          GlassDialogButton(
              label: 'Cancel', onPressed: () => Navigator.pop(ctx, false)),
          GlassDialogButton(
              primary: true,
              label: 'Receive',
              icon: FontAwesomeIcons.boxOpen,
              onPressed: () => Navigator.pop(ctx, true)),
        ],
      ),
    );
    if (confirmed != true) return;

    final d = await PosDatabase.instance.db;
    final items = await _items(po['id'] as int);
    final now = DateTime.now().toIso8601String();
    final op = Session.instance.username;
    final poNo = po['po_no'] as String;
    for (final it in items) {
      final q = (it['qty'] as num).toDouble();
      final cost = (it['unit_cost'] as num).toDouble();
      final prod = await d.query(
        'products',
        columns: ['qty_per_pack'],
        where: 'id = ?',
        whereArgs: [it['product_id']],
      );
      final qpp = prod.isEmpty
          ? 1.0
          : ((prod.first['qty_per_pack'] as num?)?.toDouble() ?? 1);
      final packCost = cost * (qpp <= 0 ? 1 : qpp);
      await d.rawUpdate(
          'UPDATE products SET stock_count = stock_count + ?, '
          'buying_cost = ?, pack_cost = ? WHERE id = ?',
          [q, cost, packCost, it['product_id']]);
      await d.insert('stock_moves', {
        'product_id': it['product_id'],
        'flow': 'in',
        'volume': q,
        'unit_cost': cost,
        'operator': op,
        'reason': 'PO $poNo',
        'at': now,
      });
    }
    await Ledger.postStockPurchase(
      value: (po['total_cost'] as num).toDouble(),
      memo: 'PO $poNo',
      operator: op,
    );
    await d.update('purchase_orders', {'status': 'received'},
        where: 'id = ?', whereArgs: [po['id']]);
    await PosDatabase.instance.audit(op, 'po_receive', poNo);
    _toast('$poNo received into stock');
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final cur = PosConfig.instance.profile.currency;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.local_shipping,
        title: 'Purchase Orders',
        pill: '${_lowStock.length} low on stock',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.filePen,
            label: 'New PO from low stock',
            onPressed: _newPo,
          ),
        ],
      ),
      child: _pos.isEmpty
          ? GlassEmptyState(
              icon: FontAwesomeIcons.truckFast,
              title: 'No purchase orders yet',
              subtitle: _lowStock.isEmpty
                  ? 'Nothing is low on stock right now'
                  : '${_lowStock.length} items are low — tap "New PO from low stock"',
            )
          : ListView.builder(
              itemCount: _pos.length,
              itemBuilder: (_, i) => _poCard(_pos[i], cur),
            ),
    );
  }

  Widget _poCard(Map<String, dynamic> po, String cur) {
    final status = po['status'] as String;
    final received = status == 'received';
    return GlassListCard(
      icon: switch (status) {
        'received' => FontAwesomeIcons.boxOpen,
        'sent' => FontAwesomeIcons.paperPlane,
        _ => FontAwesomeIcons.filePen,
      },
      iconColor: switch (status) {
        'received' => GlassLiquidTheme.accentGreen,
        'sent' => GlassLiquidTheme.accentBlue,
        _ => GlassLiquidTheme.accentOrange,
      },
      title:
          '${po['po_no']} · ${(po['supplier'] as String).isEmpty ? '—' : po['supplier']}',
      chips: [
        GlassChip(
          label: status.toUpperCase(),
          color: switch (status) {
            'received' => GlassLiquidTheme.accentGreen,
            'sent' => GlassLiquidTheme.accentBlue,
            _ => GlassLiquidTheme.accentOrange,
          },
        ),
      ],
      subtitle:
          '${DateFormat('dd MMM yyyy HH:mm').format(DateTime.parse(po['at'] as String))} · '
          '${po['operator']} · $cur ${_money.format(po['total_cost'] as num)}',
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
            tooltip: 'Print / share',
            icon: const Icon(Icons.print),
            onPressed: () => _print(po)),
        if (status == 'draft')
          IconButton(
              tooltip: 'Mark as sent',
              icon: const Icon(Icons.send),
              onPressed: () => _markSent(po)),
        if (!received)
          IconButton(
              tooltip: 'Receive into stock',
              icon: const Icon(Icons.inventory),
              onPressed: () => _receive(po)),
      ]),
    );
  }
}

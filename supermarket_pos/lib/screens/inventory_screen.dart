import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/item_master_import.dart';
import '../services/ledger.dart';
import '../services/receipt_service.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';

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

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  // ---------------------------------------------------------------------------
  // Item master import — the go-live shortcut
  // ---------------------------------------------------------------------------

  /// Bulk-load the item master from the shop's own spreadsheet: names, units,
  /// selling prices, reorder levels and barcodes.
  ///
  /// Existing catalogue rows are protected reference rows and are never
  /// changed by import. Only genuinely new SKUs are added; new rows may
  /// include initial_stock (posted like Restock). Blank barcodes get an
  /// in-store EAN-13.
  Future<void> _importItemMaster() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.fileImport,
        title: 'Import items from a spreadsheet',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Adds genuinely new items from CSV. Existing products are '
              'protected reference rows and are never changed or restocked '
              'by import. New rows may include initial_stock; that value is '
              'posted to inventory and the books.\n\n'
              'CSV cannot lock cells, so protected rows carry a validation '
              'hash and edited references are rejected. New rows without a '
              'barcode get an in-store EAN-13 automatically.',
              style: GoogleFonts.poppins(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Text(
              'Columns: ${ItemMasterImport.template.join(', ')}. '
              'Only the name is required. Headers like Item Name, SKU, UPC, '
              'PLU and Department are understood.',
              style: GoogleFonts.poppins(
                fontSize: 11,
                color: Colors.white.withOpacity(0.5),
              ),
            ),
          ],
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.pop(ctx),
          ),
          GlassDialogButton(
            label: 'Save & open template',
            icon: FontAwesomeIcons.fileArrowDown,
            onPressed: () => Navigator.pop(ctx, 'template'),
          ),
          GlassDialogButton(
            primary: true,
            label: 'Choose CSV file',
            icon: FontAwesomeIcons.folderOpen,
            onPressed: () => Navigator.pop(ctx, 'file'),
          ),
        ],
      ),
    );
    if (choice == null) return;

    if (choice == 'template') {
      try {
        final destination = await FilePicker.platform.saveFile(
          dialogTitle: 'Save item import template',
          fileName: 'item_master_template.csv',
          type: FileType.custom,
          allowedExtensions: ['csv'],
        );
        if (destination == null) return;
        final path = await ItemMasterImport.writeTemplate(
          destination: destination,
        );
        if (!mounted) return;
        final opened = await launchUrl(Uri.file(path));
        _toast(
          opened ? 'Template saved and opened' : 'Template saved to $path',
        );
      } catch (e) {
        if (!mounted) return;
        _toast('Could not write the template: $e');
      }
      return;
    }

    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );
    final path = picked?.files.single.path;
    if (path == null) return;

    final plan = await ItemMasterImport.preview(path);
    if (!mounted) return;
    if (!plan.ok) {
      _toast(plan.error!);
      return;
    }
    await _confirmItemImport(plan);
  }

  /// The dry run, shown before anything is written. Nothing has touched the
  /// database at this point — the manager is looking at what *would* happen.
  Future<void> _confirmItemImport(ItemImportPlan plan) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassDialog(
        width: 520,
        icon: FontAwesomeIcons.listCheck,
        title: 'Import ${plan.toAdd} new items?',
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _importTally(
                'New items to add',
                plan.toAdd,
                GlassLiquidTheme.accentGreen,
              ),
              _importTally(
                'Protected/invalid rows skipped',
                plan.skipped,
                GlassLiquidTheme.accentOrange,
              ),
              if (plan.problems.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Skipped rows',
                    style: GoogleFonts.poppins(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
                const SizedBox(height: 6),
                // Capped: a badly-mangled file should not produce a dialog
                // taller than the screen.
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 180),
                  child: SingleChildScrollView(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final r in plan.problems.take(50))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                'Line ${r.line} · ${r.name} — ${r.reason}',
                                style: GoogleFonts.poppins(
                                    fontSize: 12,
                                    color: GlassLiquidTheme.accentOrange),
                              ),
                            ),
                          if (plan.problems.length > 50)
                            Text('…and ${plan.problems.length - 50} more',
                                style: GoogleFonts.poppins(
                                    fontSize: 12, color: Colors.white54)),
                        ]),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Existing stock is never changed. Initial stock for each new '
                'item creates an inventory purchase journal (same as Restock).',
                style: GoogleFonts.poppins(
                    fontSize: 11, color: Colors.white.withOpacity(0.5)),
              ),
            ]),
        actions: [
          GlassDialogButton(
              label: 'Cancel', onPressed: () => Navigator.pop(ctx, false)),
          if (plan.hasWork)
            GlassDialogButton(
              primary: true,
              label: 'Import',
              icon: FontAwesomeIcons.fileImport,
              onPressed: () => Navigator.pop(ctx, true),
            ),
        ],
      ),
    );
    if (go != true) return;
    final result =
        await ItemMasterImport.apply(plan, Session.instance.username);
    if (!mounted) return;
    _toast(result.summary);
    _load();
  }

  Widget _importTally(String label, int count, Color color) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Row(children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Text('$label: ',
              style:
                  GoogleFonts.poppins(fontSize: 13, color: Colors.white70)),
          Text('$count',
              style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: Colors.white)),
        ]),
      );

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
    final unit = TextEditingController(text: p.unit);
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
    DateTime? expiry = p.expiryDate;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => GlassDialog(
          icon: FontAwesomeIcons.boxesStacked,
          title: existing == null ? 'Add product' : 'Edit product',
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            GlassField(
                controller: name, label: 'Product name', autofocus: true),
            GlassField(controller: category, label: 'Category'),
            GlassField(
                controller: unit,
                label: 'Unit of measure',
                hint: 'kg, L, pack, pc — leave blank if it does not apply'),
            GlassField(
                controller: buying,
                label: 'Stocked buying cost (shs)',
                keyboardType: TextInputType.number),
            GlassField(
                controller: limit,
                label: 'Limit price (shs)',
                keyboardType: TextInputType.number),
            GlassField(
                controller: retail,
                label: 'Retail sale price (shs)',
                keyboardType: TextInputType.number),
            if (existing == null)
              GlassField(
                  controller: stock,
                  label: 'Initial stock count',
                  keyboardType: TextInputType.number),
            GlassField(
                controller: threshold,
                label: 'Low stock threshold (default 5)',
                keyboardType: TextInputType.number),
            if (PosConfig.instance.profile.barcodeScanner ||
                PosConfig.instance.profile.barcodeLabelPrinter)
              GlassField(controller: barcode, label: 'Barcode (scan or type)'),
            Align(
              alignment: Alignment.centerLeft,
              child: GlassActionButton(
                icon: FontAwesomeIcons.calendarDay,
                label: expiry == null
                    ? 'Expiration date (calendar)'
                    : DateFormat('dd MMM yyyy').format(expiry!),
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 3650)),
                    initialDate: expiry ??
                        DateTime.now().add(const Duration(days: 365)),
                  );
                  if (picked != null) setD(() => expiry = picked);
                },
              ),
            ),
          ]),
          actions: [
            GlassDialogButton(
                label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
            GlassDialogButton(
              primary: true,
              label: 'Save',
              icon: FontAwesomeIcons.floppyDisk,
              onPressed: () async {
                p
                  ..name = name.text
                  ..category = category.text
                  ..unit = unit.text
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
                    await Ledger.postStockPurchase(
                      value: p.stockCount * p.buyingCost,
                      memo: 'initial stock ${p.name}',
                      operator: s.username,
                    );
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
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.boxOpen,
        title: 'Restock ${p.name}',
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          GlassField(
              controller: volume,
              label: 'Volume added',
              autofocus: true,
              keyboardType: TextInputType.number),
          GlassField(
              controller: cost,
              label: 'Unit buying cost (shs)',
              keyboardType: TextInputType.number),
          GlassField(controller: reason, label: 'Flow reason'),
        ]),
        actions: [
          GlassDialogButton(
              label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
          GlassDialogButton(
            primary: true,
            label: 'Restock',
            icon: FontAwesomeIcons.boxOpen,
            onPressed: () async {
              final v = double.tryParse(volume.text.replaceAll(',', '')) ?? 0;
              if (v <= 0) return;
              final unitCost = double.tryParse(cost.text) ?? p.buyingCost;
              final d = await PosDatabase.instance.db;
              await d.rawUpdate(
                  'UPDATE products SET stock_count = stock_count + ?, buying_cost = ? WHERE id = ?',
                  [v, unitCost, p.id]);
              await d.insert('stock_moves', {
                'product_id': p.id,
                'flow': 'in',
                'volume': v,
                'unit_cost': unitCost,
                'operator': Session.instance.username,
                'reason':
                    reason.text.trim().isEmpty ? 'restock' : reason.text.trim(),
                'at': DateTime.now().toIso8601String(),
              });
              await Ledger.postStockPurchase(
                value: v * unitCost,
                memo: 'restock ${p.name}',
                operator: Session.instance.username,
              );
              await PosDatabase.instance.audit(
                  Session.instance.username, 'restock', '${p.name} +$v');
              if (ctx.mounted) Navigator.pop(ctx);
              _load();
            },
          ),
        ],
      ),
    );
  }

  Future<void> _addTag(Product p) async {
    final tag = TextEditingController(text: p.tag);
    await showDialog(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.tag,
        title: 'Tag ${p.name}',
        content: GlassField(
            controller: tag,
            label: 'Tag',
            autofocus: true,
            hint: 'e.g. fertilizer, seasonal'),
        actions: [
          GlassDialogButton(
              label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
          GlassDialogButton(
            primary: true,
            label: 'Save',
            icon: FontAwesomeIcons.floppyDisk,
            onPressed: () async {
              final d = await PosDatabase.instance.db;
              await d.update('products', {'tag': tag.text.trim()},
                  where: 'id = ?', whereArgs: [p.id]);
              if (ctx.mounted) Navigator.pop(ctx);
              _load();
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasPrinter = PosConfig.instance.profile.barcodeLabelPrinter;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.inventory_2,
        title: 'Inventory',
        pill: '${_products.length} products',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.plus,
            label: 'Add product',
            onPressed: () => _productDialog(),
          ),
          GlassActionButton(
            icon: FontAwesomeIcons.fileImport,
            label: 'Import items',
            onPressed: _importItemMaster,
          ),
        ],
      ),
      search: GlassSearchBar(
        hintText: 'Search products...',
        onChanged: (v) {
          _filter = v;
          _load();
        },
      ),
      child: Column(children: [
        GlassPanel(
          padding: EdgeInsets.zero,
          child: TabBar(
            controller: _tabs,
            dividerColor: Colors.transparent,
            indicatorColor: GlassLiquidTheme.accentBlue,
            labelStyle:
                GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.w600),
            unselectedLabelStyle: GoogleFonts.poppins(fontSize: 14),
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: const [
              Tab(text: 'Product Catalog'),
              Tab(text: 'Replenishment Ledger'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(controller: _tabs, children: [
            // --- Catalog ---
            _products.isEmpty
                ? const GlassEmptyState(
                    icon: FontAwesomeIcons.boxesStacked,
                    title: 'No products found',
                    subtitle: 'Add your first product to start selling',
                  )
                : ListView.builder(
                    itemCount: _products.length,
                    itemBuilder: (_, i) {
                      final p = _products[i];
                      return GlassListCard(
                        icon: FontAwesomeIcons.boxesStacked,
                        iconColor: p.expired
                            ? GlassLiquidTheme.accentRed
                            : (p.lowStock
                                ? GlassLiquidTheme.accentOrange
                                : GlassLiquidTheme.accentTeal),
                        title: p.name,
                        chips: [
                          if (p.tag.isNotEmpty)
                            GlassChip(
                                label: p.tag,
                                color: GlassLiquidTheme.accentBlue),
                          if (p.lowStock)
                            const GlassChip(
                                label: 'LOW',
                                color: GlassLiquidTheme.accentOrange),
                          if (p.expired)
                            const GlassChip(
                                label: 'EXPIRED',
                                color: GlassLiquidTheme.accentRed),
                        ],
                        subtitle:
                            'Buy ${_money.format(p.buyingCost)} · Limit ${_money.format(p.limitPrice)} · '
                            'Retail ${_money.format(p.retailPrice)} · Stock ${_money.format(p.stockCount)}'
                            '${p.unit.isEmpty ? '' : ' ${p.unit}'}'
                            '${p.expiryDate != null ? ' · Exp ${DateFormat('dd/MM/yy').format(p.expiryDate!)}' : ''}',
                        trailing:
                            Row(mainAxisSize: MainAxisSize.min, children: [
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
                      );
                    },
                  ),
            // --- Replenishment ledger ---
            ListView(children: [
              GlassDataTable(
                columns: const [
                  'Date & time',
                  'Product',
                  'Flow',
                  'Volume',
                  'Unit buying cost',
                  'Operator',
                  'Flow reason',
                ],
                rows: [
                  for (final m in _moves)
                    [
                      Text(DateFormat('dd/MM/yy HH:mm')
                          .format(DateTime.parse(m['at'] as String))),
                      Text(m['product_name'] as String),
                      Text((m['flow'] as String).toUpperCase(),
                          style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: m['flow'] == 'in'
                                  ? GlassLiquidTheme.accentGreen
                                  : GlassLiquidTheme.accentOrange)),
                      Text(_money.format((m['volume'] as num))),
                      Text(_money.format((m['unit_cost'] as num))),
                      Text(m['operator'] as String),
                      Text(m['reason'] as String),
                    ],
                ],
              ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

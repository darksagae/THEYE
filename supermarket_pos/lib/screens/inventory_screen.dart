import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/item_master_import.dart';
import '../services/ledger.dart';
import '../services/receipt_service.dart';
import 'package:theye_ui/theme.dart';
import 'package:theye_pos/theye_pos.dart'
    show PhotoStore, PictureTile, TradeProfile;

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
    final rows = await d.query(
      'products',
      where: _filter.isEmpty ? 'active = 1' : 'active = 1 AND name LIKE ?',
      whereArgs: _filter.isEmpty ? null : ['%$_filter%'],
      orderBy: 'name',
    );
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
  /// It creates and updates the products the till sells, but writes no stock
  /// and posts nothing to the books, which is why it is safe to run at go-live
  /// when the item count is the real pain.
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
              'Loads item names, units, selling prices, reorder levels and '
              'barcodes from a CSV. Items already on file are updated in '
              'place, so a corrected file can simply be imported again.\n\n'
              'No stock and no accounting is touched — you will still '
              'receive stock through Restock, which is what posts it to the '
              'books.',
              style: GoogleFonts.poppins(
                color: GlassLiquidTheme.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Columns: ${ItemMasterImport.template.join(', ')}. '
              'Only the name is required.',
              style: GoogleFonts.poppins(
                fontSize: 11,
                color: GlassLiquidTheme.textTertiary,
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
            label: 'Write template',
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
        final path = await ItemMasterImport.writeTemplate();
        if (!mounted) return;
        _toast('Template written to $path');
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
        title: 'Import ${plan.toAdd + plan.toUpdate} items?',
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
              'Existing items to update',
              plan.toUpdate,
              GlassLiquidTheme.accentBlue,
            ),
            _importTally(
              'Rows skipped',
              plan.skipped,
              GlassLiquidTheme.accentOrange,
            ),
            if (plan.problems.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'Skipped rows',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: GlassLiquidTheme.textPrimary,
                ),
              ),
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
                              color: GlassLiquidTheme.accentOrange,
                            ),
                          ),
                        ),
                      if (plan.problems.length > 50)
                        Text(
                          '…and ${plan.problems.length - 50} more',
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            color: GlassLiquidTheme.textTertiary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'Stock counts stay as they are and no journal entry is made, '
              'so nothing on your trial balance moves.',
              style: GoogleFonts.poppins(
                fontSize: 11,
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
          ],
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.pop(ctx, false),
          ),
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
    final result = await ItemMasterImport.apply(
      plan,
      Session.instance.username,
    );
    if (!mounted) return;
    _toast(result.summary);
    _load();
  }

  Widget _importTally(String label, int count, Color color) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Text(
          '$label: ',
          style: GoogleFonts.poppins(
            fontSize: 13,
            color: GlassLiquidTheme.textSecondary,
          ),
        ),
        Text(
          '$count',
          style: GoogleFonts.poppins(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
      ],
    ),
  );

  Future<void> _productDialog({Product? existing}) async {
    final p =
        existing ??
        Product(
          name: '',
          buyingCost: 0,
          limitPrice: 0,
          retailPrice: 0,
          lowStockThreshold: PosConfig.instance.profile.defaultLowStockThreshold
              .toDouble(),
        );
    // What this shop sells decides the wording and which optional fields are
    // worth showing. Read once, here, rather than in five widget builders.
    final trade = TradeProfile.byId(PosConfig.instance.profile.trade);

    final name = TextEditingController(text: p.name);
    final category = TextEditingController(text: p.category);
    final unit = TextEditingController(text: p.unit);
    final buying = TextEditingController(
      text: existing == null ? '' : p.buyingCost.toString(),
    );
    final limit = TextEditingController(
      text: existing == null ? '' : p.limitPrice.toString(),
    );
    final retail = TextEditingController(
      text: existing == null ? '' : p.retailPrice.toString(),
    );
    final stock = TextEditingController(
      text: existing == null ? '' : p.stockCount.toString(),
    );
    final threshold = TextEditingController(
      text: p.lowStockThreshold.toString(),
    );
    final barcode = TextEditingController(text: p.barcode ?? '');
    final size = TextEditingController(text: p.size);
    final colour = TextEditingController(text: p.colour);
    final batchNo = TextEditingController(text: p.batchNo);
    DateTime? expiry = p.expiryDate;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => GlassDialog(
          icon: FontAwesomeIcons.boxesStacked,
          title: existing == null ? 'Add product' : 'Edit product',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassField(
                controller: name,
                label:
                    '${trade.itemNoun[0].toUpperCase()}'
                    '${trade.itemNoun.substring(1)} name',
                autofocus: true,
              ),
              GlassField(controller: category, label: 'Category'),
              // Shown only where the trade uses it. A hardware shop sells by the
              // bag and the metre; a boutique sells garments, not quantities of
              // them, and a field it always leaves blank hides the ones it does
              // fill in.
              if (trade.showsUnit)
                GlassField(
                  controller: unit,
                  label: 'Unit of measure',
                  hint: 'kg, L, pack, pc — leave blank if it does not apply',
                ),
              GlassField(
                controller: buying,
                label: 'Stocked buying cost (shs)',
                keyboardType: TextInputType.number,
              ),
              GlassField(
                controller: limit,
                label: 'Limit price (shs)',
                keyboardType: TextInputType.number,
              ),
              GlassField(
                controller: retail,
                label: 'Retail sale price (shs)',
                keyboardType: TextInputType.number,
              ),
              if (existing == null)
                GlassField(
                  controller: stock,
                  label: 'Initial stock count',
                  keyboardType: TextInputType.number,
                ),
              GlassField(
                controller: threshold,
                label: 'Low stock threshold (default 5)',
                keyboardType: TextInputType.number,
              ),
              if (PosConfig.instance.profile.barcodeScanner ||
                  PosConfig.instance.profile.barcodeLabelPrinter)
                GlassField(
                  controller: barcode,
                  label: 'Barcode (scan or type)',
                ),
              // A boutique cannot work without these two: the same dress in two
              // sizes is two lines on the shelf and two things to count.
              if (trade.showsSizeAndColour) ...[
                GlassField(
                  controller: size,
                  label: 'Size',
                  hint: 'S, M, 40, 8½',
                ),
                GlassField(controller: colour, label: 'Colour'),
              ],
              // The number a recall is announced by. A pharmacy that cannot
              // answer "which batch" has to pull the whole shelf.
              if (trade.showsBatch)
                GlassField(controller: batchNo, label: 'Batch or lot number'),
              // Groceries and agricultural inputs expire. Cement, hinges and
              // dresses do not, and asking a hardware shop for an expiry date on
              // every line teaches the counter to ignore the dialog.
              if (trade.showsExpiry)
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
                        lastDate: DateTime.now().add(
                          const Duration(days: 3650),
                        ),
                        initialDate:
                            expiry ??
                            DateTime.now().add(const Duration(days: 365)),
                      );
                      if (picked != null) setD(() => expiry = picked);
                    },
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
                  ..barcode = barcode.text.trim().isEmpty
                      ? null
                      : barcode.text.trim()
                  // A field the trade does not show keeps whatever the row
                  // already had. Writing back a hidden field's blank would
                  // quietly wipe a boutique's sizes the first time somebody
                  // switched the shop to hardware and edited a line.
                  ..size = size.text
                  ..colour = colour.text
                  ..batchNo = batchNo.text
                  ..expiryDate = expiry;
                final err = p.validate();
                if (err != null) {
                  ScaffoldMessenger.of(
                    ctx,
                  ).showSnackBar(SnackBar(content: Text(err)));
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
                  await PosDatabase.instance.audit(
                    s.username,
                    'product_add',
                    p.name,
                  );
                } else {
                  await d.update(
                    'products',
                    p.toRow(),
                    where: 'id = ?',
                    whereArgs: [p.id],
                  );
                  await PosDatabase.instance.audit(
                    s.username,
                    'product_edit',
                    p.name,
                  );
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
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassField(
              controller: volume,
              label: 'Volume added',
              autofocus: true,
              keyboardType: TextInputType.number,
            ),
            GlassField(
              controller: cost,
              label: 'Unit buying cost (shs)',
              keyboardType: TextInputType.number,
            ),
            GlassField(controller: reason, label: 'Flow reason'),
          ],
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.pop(ctx),
          ),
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
                [v, unitCost, p.id],
              );
              await d.insert('stock_moves', {
                'product_id': p.id,
                'flow': 'in',
                'volume': v,
                'unit_cost': unitCost,
                'operator': Session.instance.username,
                'reason': reason.text.trim().isEmpty
                    ? 'restock'
                    : reason.text.trim(),
                'at': DateTime.now().toIso8601String(),
              });
              await Ledger.postStockPurchase(
                value: v * unitCost,
                memo: 'restock ${p.name}',
                operator: Session.instance.username,
              );
              await PosDatabase.instance.audit(
                Session.instance.username,
                'restock',
                '${p.name} +$v',
              );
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
          hint: 'e.g. fertilizer, seasonal',
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.pop(ctx),
          ),
          GlassDialogButton(
            primary: true,
            label: 'Save',
            icon: FontAwesomeIcons.floppyDisk,
            onPressed: () async {
              final d = await PosDatabase.instance.db;
              await d.update(
                'products',
                {'tag': tag.text.trim()},
                where: 'id = ?',
                whereArgs: [p.id],
              );
              if (ctx.mounted) Navigator.pop(ctx);
              _load();
            },
          ),
        ],
      ),
    );
  }

  /// Puts a picture on a product, or takes it off.
  ///
  /// Optional throughout: nothing requires one, nothing nags for one, and a
  /// product without one shows its initials -- which tells one row from the
  /// next, where a repeated grey placeholder does not.
  Future<void> _setPicture(Product product) async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = picked?.files.single.path;
    if (path == null) return;

    // Copied into this product's own folder rather than referenced where it
    // was picked from: a path into somebody's Downloads stops working the
    // moment the file is tidied away, and a catalogue of broken images is
    // worse than one with none.
    final stored = await PhotoStore.import(
      sourcePath: path,
      basename: 'product_${product.id}',
    );
    if (!mounted) return;
    if (stored == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'That is not a picture this can show. '
            'Use a JPG, PNG or WebP.',
          ),
        ),
      );
      return;
    }
    await PosDatabase.instance.setProductImage(product.id!, stored);
    await _load();
  }

  Future<void> _clearPicture(Product product) async {
    await PhotoStore.removeFor('product_${product.id}');
    await PosDatabase.instance.setProductImage(product.id!, null);
    await _load();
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
      child: Column(
        children: [
          GlassPanel(
            padding: EdgeInsets.zero,
            child: TabBar(
              controller: _tabs,
              dividerColor: Colors.transparent,
              indicatorColor: GlassLiquidTheme.accentBlue,
              labelStyle: GoogleFonts.poppins(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
              unselectedLabelStyle: GoogleFonts.poppins(fontSize: 14),
              labelColor: GlassLiquidTheme.textPrimary,
              unselectedLabelColor: GlassLiquidTheme.textSecondary,
              tabs: const [
                Tab(text: 'Product Catalog'),
                Tab(text: 'Replenishment Ledger'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              children: [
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
                            // Tapping the picture sets or changes it; holding clears it.
                            // A separate button per row would crowd a list that already
                            // carries the stock, the price and the warnings.
                            leading: InkWell(
                              onTap: () => _setPicture(p),
                              onLongPress: p.imagePath == null
                                  ? null
                                  : () => _clearPicture(p),
                              child: PictureTile(
                                name: p.name,
                                path: p.imagePath,
                              ),
                            ),
                            title: p.name,
                            chips: [
                              if (p.tag.isNotEmpty)
                                GlassChip(
                                  label: p.tag,
                                  color: GlassLiquidTheme.accentBlue,
                                ),
                              if (p.lowStock)
                                GlassChip(
                                  label: 'LOW',
                                  color: GlassLiquidTheme.accentOrange,
                                ),
                              if (p.expired)
                                GlassChip(
                                  label: 'EXPIRED',
                                  color: GlassLiquidTheme.accentRed,
                                ),
                            ],
                            subtitle:
                                'Buy ${_money.format(p.buyingCost)} · Limit ${_money.format(p.limitPrice)} · '
                                'Retail ${_money.format(p.retailPrice)} · Stock ${_money.format(p.stockCount)}'
                                '${p.unit.isEmpty ? '' : ' ${p.unit}'}'
                                '${p.expiryDate != null ? ' · Exp ${DateFormat('dd/MM/yy').format(p.expiryDate!)}' : ''}',
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Restock',
                                  icon: const Icon(Icons.add_box),
                                  onPressed: () => _restock(p),
                                ),
                                if (hasPrinter)
                                  IconButton(
                                    tooltip: 'Print label',
                                    icon: const Icon(Icons.qr_code_2),
                                    onPressed: () async {
                                      final bytes =
                                          await ReceiptService.productLabel(p);
                                      await Printing.layoutPdf(
                                        onLayout: (_) => bytes,
                                      );
                                    },
                                  ),
                                IconButton(
                                  tooltip: 'Add tag',
                                  icon: const Icon(Icons.sell),
                                  onPressed: () => _addTag(p),
                                ),
                                IconButton(
                                  tooltip: 'Edit',
                                  icon: const Icon(Icons.edit),
                                  onPressed: () => _productDialog(existing: p),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                // --- Replenishment ledger ---
                ListView(
                  children: [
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
                            Text(
                              DateFormat(
                                'dd/MM/yy HH:mm',
                              ).format(DateTime.parse(m['at'] as String)),
                            ),
                            Text(m['product_name'] as String),
                            Text(
                              (m['flow'] as String).toUpperCase(),
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: m['flow'] == 'in'
                                    ? GlassLiquidTheme.accentGreen
                                    : GlassLiquidTheme.accentOrange,
                              ),
                            ),
                            Text(_money.format((m['volume'] as num))),
                            Text(_money.format((m['unit_cost'] as num))),
                            Text(m['operator'] as String),
                            Text(m['reason'] as String),
                          ],
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

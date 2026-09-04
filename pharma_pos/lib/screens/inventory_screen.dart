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
import '../services/drug_catalog.dart';
import '../services/ledger.dart';
import '../services/receipt_service.dart';
import 'package:theye_ui/theme.dart';
import 'package:theye_pos/theye_pos.dart' show PhotoStore, PictureTile;

/// Inventory vouchers: the medicine catalogue and the replenishment ledger
/// (manager only). Every voucher carries a batch number and an expiry date —
/// in a pharmacy those two are the whole point.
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
  List<Map<String, dynamic>> _staff = [];
  int _catalogSize = 0;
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
    final staff = await d.query('staff',
        where: 'active = 1', orderBy: 'role DESC, username');
    final catalogSize = await DrugCatalog.count();
    if (!mounted) return;
    setState(() {
      _products = rows.map(Product.fromRow).toList();
      _moves = moves;
      _staff = staff;
      _catalogSize = catalogSize;
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Import the pharmacy's own drug list (the medicines available in Uganda)
  /// so staff pick a name instead of typing it.
  Future<void> _importDrugList() async {
    final r = await FilePicker.platform
        .pickFiles(type: FileType.custom, allowedExtensions: ['csv']);
    final path = r?.files.single.path;
    if (path == null) return;
    final result = await DrugCatalog.importCsv(path);
    if (!mounted) return;
    _toast(result.ok
        ? 'Drug list imported: ${result.imported} added, ${result.skipped} skipped'
        : result.error!);
    _load();
  }

  Future<void> _writeDrugTemplate() async {
    final path = await DrugCatalog.writeTemplate();
    if (!mounted) return;
    _toast('Blank drug list written to $path — fill it in and import it.');
  }

  void _toast(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m)));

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
    final supplier = TextEditingController(text: p.supplier);
    final reorderQty = TextEditingController(
        text: p.reorderQty == 0 ? '' : p.reorderQty.toString());
    // Shared filter text: typing the name on the left drives the catalogue
    // filter on the right; typing on the right only filters (never the form).
    final catalogQuery = TextEditingController();
    DateTime? expiry = p.expiryDate;
    // Sales ledger: start with everyone ticked, the manager deselects.
    final allStaffIds = _staff.map((s) => s['id'] as int).toList();
    final allowed = <int>{
      ...(p.salesLedger.isEmpty ? allStaffIds : p.salesLedger)
    };

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final catalogOn = _catalogSize > 0;
          // Two-pane add: the form on the LEFT, the searchable drug catalogue
          // on the RIGHT, so the client filters a known drug and taps it in.
          final dialogW = catalogOn
              ? (MediaQuery.of(context).size.width - 48).clamp(560.0, 900.0)
              : 440.0;
          final formFields = <Widget>[
            // Batch number and expiry date lead the form — the pharmacy's
            // two non-negotiable facts.
            GlassField(
                controller: batch,
                label: 'Batch number (required)',
                autofocus: true),
            _expiryPicker(ctx, expiry, (d) => setD(() => expiry = d)),
            GlassField(
                controller: name,
                label: 'Medicine name',
                onChanged: (v) => catalogQuery.text = v),
            GlassField(controller: category, label: 'Category'),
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
            GlassField(
                controller: reorderQty,
                label: 'Reorder quantity (blank = auto)',
                keyboardType: TextInputType.number),
            GlassField(controller: supplier, label: 'Supplier (optional)'),
            if (PosConfig.instance.profile.barcodeScanner ||
                PosConfig.instance.profile.barcodeLabelPrinter)
              GlassField(controller: barcode, label: 'Barcode (scan or type)'),
            _salesLedgerPicker(allStaffIds, allowed, setD),
          ];
          return GlassDialog(
            width: dialogW,
            icon: FontAwesomeIcons.boxesStacked,
            title: existing == null ? 'Add medicine' : 'Edit medicine',
            content: catalogOn
                ? SizedBox(
                    height: 460,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // LEFT — the add-product form
                        Expanded(
                          flex: 3,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.only(right: 6),
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: formFields),
                          ),
                        ),
                        const SizedBox(width: 16),
                        // RIGHT — filter the catalogue, tap to fill the form
                        SizedBox(
                          width: 300,
                          child: _CatalogFilterPanel(
                            catalogSize: _catalogSize,
                            query: catalogQuery,
                            onPick: (e) {
                              name.text = e.label;
                              if (category.text.trim().isEmpty &&
                                  e.category.isNotEmpty) {
                                category.text = e.category;
                              }
                              setD(() {});
                            },
                          ),
                        ),
                      ],
                    ),
                  )
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    ...formFields,
                    Padding(
                      padding: const EdgeInsets.only(top: 8, left: 4),
                      child: Text(
                        'No drug list loaded — import your CSV from the '
                        'Inventory header to filter a catalogue while adding.',
                        style: GoogleFonts.poppins(
                            fontSize: 11,
                            color: GlassLiquidTheme.textTertiary),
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
                  ..reorderQty =
                      double.tryParse(reorderQty.text.replaceAll(',', '')) ?? 0
                  ..supplier = supplier.text.trim()
                  ..expiryDate = expiry
                  // Everybody ticked is stored as "everybody", so staff added
                  // later can sell it too.
                  ..salesLedger = allowed.length == allStaffIds.length
                      ? []
                      : (allowed.toList()..sort());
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
          );
        },
      ),
    );
  }

  /// Expiry date, sitting directly under the batch number.
  Widget _expiryPicker(
      BuildContext ctx, DateTime? expiry, void Function(DateTime) onPicked) {
    final expired = expiry != null && expiry.isBefore(DateTime.now());
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: GlassActionButton(
          icon: FontAwesomeIcons.calendarDay,
          label: expiry == null
              ? 'Expiry date (required)'
              : 'Expires ${DateFormat('dd MMM yyyy').format(expiry)}'
                  '${expired ? '  ·  ALREADY EXPIRED' : ''}',
          onPressed: () async {
            final picked = await showDatePicker(
              context: ctx,
              firstDate: DateTime.now(),
              lastDate: DateTime.now().add(const Duration(days: 3650)),
              initialDate:
                  expiry ?? DateTime.now().add(const Duration(days: 365)),
            );
            if (picked != null) onPicked(picked);
          },
        ),
      ),
    );
  }

  /// Sales ledger — the staff allowed to sell this medicine. Everyone is
  /// ticked by default; the manager deselects the ones who should not.
  Widget _salesLedgerPicker(
      List<int> allStaffIds, Set<int> allowed, StateSetter setD) {
    if (_staff.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Sales ledger',
              style: GoogleFonts.poppins(
                  color: GlassLiquidTheme.textPrimary, fontWeight: FontWeight.w600)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'who may sell this medicine — all selected by default',
              style: GoogleFonts.poppins(
                  fontSize: 11, color: GlassLiquidTheme.textTertiary),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final s in _staff)
              FilterChip(
                selected: allowed.contains(s['id'] as int),
                label: Text('${s['username']}'
                    '${s['role'] == 'manager' ? ' (manager)' : ''}'),
                labelStyle: TextStyle(color: GlassLiquidTheme.textPrimary),
                backgroundColor: GlassLiquidTheme.textDisabled,
                selectedColor: GlassLiquidTheme.accentTeal.withOpacity(0.35),
                checkmarkColor: GlassLiquidTheme.textPrimary,
                onSelected: (on) => setD(() {
                  final id = s['id'] as int;
                  if (on) {
                    allowed.add(id);
                  } else if (allowed.length > 1) {
                    allowed.remove(id);
                  }
                }),
              ),
          ],
        ),
      ]),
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
          content: Text('That is not a picture this can show. '
              'Use a JPG, PNG or WebP.'),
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
        title: 'Inventory Vouchers',
        pill: '${_products.length} medicines',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.plus,
            label: 'Add product',
            onPressed: () => _productDialog(),
          ),
          GlassActionButton(
            icon: FontAwesomeIcons.fileCsv,
            label: _catalogSize == 0
                ? 'Import drug list'
                : 'Drug list · $_catalogSize',
            onPressed: _importDrugList,
          ),
          GlassActionButton(
            icon: FontAwesomeIcons.fileArrowDown,
            label: 'Blank drug list',
            onPressed: _writeDrugTemplate,
          ),
        ],
      ),
      search: GlassSearchBar(
        hintText: 'Search medicines, batch number or category...',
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
            labelColor: GlassLiquidTheme.textPrimary,
            unselectedLabelColor: GlassLiquidTheme.textSecondary,
            tabs: const [
              Tab(text: 'Medicine Vouchers'),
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
                    title: 'No medicines found',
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
                          onLongPress:
                              p.imagePath == null ? null : () => _clearPicture(p),
                          child: PictureTile(name: p.name, path: p.imagePath),
                        ),
                        title: p.name,
                        chips: [
                          // Batch and expiry ride at the front of every card.
                          if (p.batchNo.isNotEmpty)
                            GlassChip(
                                label: 'BATCH ${p.batchNo}',
                                color: GlassLiquidTheme.accentPurple),
                          if (p.expiryDate != null)
                            GlassChip(
                                label:
                                    'EXP ${DateFormat('dd/MM/yy').format(p.expiryDate!)}',
                                color: p.expired
                                    ? GlassLiquidTheme.accentRed
                                    : GlassLiquidTheme.accentTeal),
                          if (p.expired)
                            GlassChip(
                                label: 'EXPIRED — CANNOT SELL',
                                color: GlassLiquidTheme.accentRed),
                          if (p.tag.isNotEmpty)
                            GlassChip(
                                label: p.tag,
                                color: GlassLiquidTheme.accentBlue),
                          if (p.lowStock)
                            GlassChip(
                                label: 'LOW',
                                color: GlassLiquidTheme.accentOrange),
                          if (!p.sellableByAll)
                            GlassChip(
                                label:
                                    'LEDGER · ${p.salesLedger.length} staff',
                                color: GlassLiquidTheme.accentBlue),
                        ],
                        subtitle:
                            'Buy ${_money.format(p.buyingCost)} · Limit ${_money.format(p.limitPrice)} · '
                            'Retail ${_money.format(p.retailPrice)} · Stock ${_money.format(p.stockCount)}',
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
                  'Medicine',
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

/// The right-hand pane of the add-medicine dialog: a live filter over the drug
/// catalogue, in the same glass theme as the form. It shares its [query] with
/// the left "Medicine name" field — typing the name on the left filters here,
/// and typing here filters too, but only *tapping* a result fills the form.
class _CatalogFilterPanel extends StatefulWidget {
  final int catalogSize;
  final TextEditingController query;
  final void Function(DrugCatalogEntry) onPick;

  const _CatalogFilterPanel({
    required this.catalogSize,
    required this.query,
    required this.onPick,
  });

  @override
  State<_CatalogFilterPanel> createState() => _CatalogFilterPanelState();
}

class _CatalogFilterPanelState extends State<_CatalogFilterPanel> {
  List<DrugCatalogEntry> _results = const [];
  bool _loading = false;
  String _last = ' ';

  @override
  void initState() {
    super.initState();
    widget.query.addListener(_onQuery);
    _onQuery();
  }

  @override
  void dispose() {
    widget.query.removeListener(_onQuery);
    super.dispose();
  }

  void _onQuery() {
    final t = widget.query.text.trim();
    if (t == _last) return;
    _last = t;
    _run(t);
  }

  Future<void> _run(String text) async {
    if (text.isEmpty) {
      setState(() {
        _results = const [];
        _loading = false;
      });
      return;
    }
    setState(() => _loading = true);
    final r = await DrugCatalog.search(text, limit: 60);
    // Ignore a stale response if the query moved on while we waited.
    if (mounted && widget.query.text.trim() == text) {
      setState(() {
        _results = r;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      // Same glass surface + borders as every other panel in the app.
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.25)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          FaIcon(FontAwesomeIcons.bookMedical,
              size: 13, color: GlassLiquidTheme.textSecondary),
          const SizedBox(width: 8),
          Text('Drug catalogue',
              style: GoogleFonts.poppins(
                  color: GlassLiquidTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
          const Spacer(),
          Text('${widget.catalogSize}',
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textTertiary, fontSize: 11)),
        ]),
        const SizedBox(height: 2),
        Text('Filter — tap a drug to fill the form',
            style: GoogleFonts.poppins(color: GlassLiquidTheme.textTertiary, fontSize: 10)),
        const SizedBox(height: 12),
        GlassField(
          controller: widget.query,
          label: 'Filter drugs',
          hint: 'name or generic',
        ),
        Expanded(child: _list()),
      ]),
    );
  }

  Widget _list() {
    if (widget.query.text.trim().isEmpty) {
      return _hint('Type a medicine name — here or on the left');
    }
    if (_loading && _results.isEmpty) {
      return const Center(
          child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2)));
    }
    if (_results.isEmpty) {
      return _hint('No match in the catalogue');
    }
    return ListView.separated(
      padding: EdgeInsets.zero,
      itemCount: _results.length,
      separatorBuilder: (_, __) =>
          Divider(height: 1, color: Colors.white.withOpacity(0.08)),
      itemBuilder: (_, i) {
        final e = _results[i];
        final sub = [
          if (e.genericName.isNotEmpty) e.genericName,
          if (e.category.isNotEmpty) e.category,
        ].join(' · ');
        return ListTile(
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          title: Text(e.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontSize: 12.5)),
          subtitle: sub.isEmpty
              ? null
              : Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                      color: GlassLiquidTheme.textTertiary, fontSize: 10.5)),
          trailing: Icon(Icons.add_circle_outline,
              size: 18, color: GlassLiquidTheme.textTertiary),
          onTap: () => widget.onPick(e),
        );
      },
    );
  }

  Widget _hint(String t) => Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(t,
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(color: GlassLiquidTheme.borderSubtle, fontSize: 12)),
        ),
      );
}

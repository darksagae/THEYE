import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey, rootBundle;
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/pos_config.dart';
import '../db/pos_database.dart';
import '../models/models.dart';
import '../services/commodity_catalog.dart';
import '../services/item_master_import.dart';
import '../services/inventory_transactions.dart';
import '../services/receipt_service.dart';
import 'package:theye_ui/theme.dart';
// The shared keyboard layer. `show`, because this till keeps its own
// Session and PosConfig and a bare import would make those ambiguous.
import 'package:theye_pos/theye_pos.dart'
    show PosAction, ScreenShortcuts, kCreateKey, kDeleteKey, kFindKey, kRefreshKey;
import 'package:theye_pos/theye_pos.dart' show PhotoStore, PictureTile;

/// Commodity catalog + replenishment ledger (manager only). The imported
/// agro/vet product list is a live filter inside the add-commodity dialog —
/// the manager filters a known product and taps it to fill the form.
class InventoryScreen extends StatefulWidget {
  const InventoryScreen({super.key});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen>
    with SingleTickerProviderStateMixin {
  final _money = NumberFormat('#,##0');
  late final TabController _tabs = TabController(length: 3, vsync: this);
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  List<Product> _products = [];
  List<Map<String, dynamic>> _moves = [];
  List<Map<String, dynamic>> _changes = [];
  int _catalogSize = 0;
  int _totalItems = 0;
  int _stockedItems = 0;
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
    final changes = await d.rawQuery('''
      SELECT c.*, p.name AS product_name FROM product_changes c
      JOIN products p ON p.id = c.product_id
      ORDER BY c.at DESC, c.id DESC LIMIT 500''');
    final counts = await d.rawQuery('''
      SELECT COUNT(*) AS total,
             SUM(CASE WHEN stock_count > 0 THEN 1 ELSE 0 END) AS stocked
      FROM products WHERE active = 1''');
    final catalogSize = await CommodityCatalog.count();
    if (!mounted) return;
    setState(() {
      _products = rows.map(Product.fromRow).toList();
      _moves = moves;
      _changes = changes;
      _catalogSize = catalogSize;
      _totalItems = (counts.first['total'] as int?) ?? 0;
      _stockedItems = (counts.first['stocked'] as int?) ?? 0;
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Import the client's own agro/vet product list (their supplier's price
  /// list) so staff pick a name instead of typing it.
  Future<void> _importCommodityList() async {
    final r = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
    );
    final path = r?.files.single.path;
    if (path == null) return;
    final result = await CommodityCatalog.importCsv(path);
    if (!mounted) return;
    _toast(
      result.ok
          ? 'Product list imported: ${result.imported} added, ${result.skipped} skipped'
          : result.error!,
    );
    _load();
  }

  /// One tap to load the bundled Uganda agro/vet catalogue that ships with the
  /// app, for a client who has not supplied their own list yet.
  Future<void> _loadBundledCatalog() async {
    // Both official Uganda registers: the MAAIF agricultural-chemicals list
    // (crops) and the NDA veterinary-medicines list (animals). They land in
    // one catalogue, kept apart by the category ('Crop protection' / 'Veterinary').
    var added = 0, skipped = 0;
    for (final asset in const [
      'data/agricultural_chemicals_uganda.csv',
      'data/veterinary_medicines_uganda.csv',
    ]) {
      final raw = await rootBundle.loadString(asset);
      final res = await CommodityCatalog.importLines(
        raw.split(RegExp(r'\r?\n')),
      );
      added += res.imported;
      skipped += res.skipped;
    }
    if (!mounted) return;
    _toast('Uganda registers loaded: $added added, $skipped skipped');
    _load();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  /// Wipe the imported reference catalogue (both crop and vet). Stocked
  /// commodities are untouched — this only clears the pick-from list.
  Future<void> _clearCatalog() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.trashCan,
        title: 'Empty the product catalogue?',
        content: Text(
          'This removes all $_catalogSize imported reference products '
          '(crop + veterinary). Your stocked commodities are not affected.',
          style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, fontSize: 13),
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.pop(ctx, false),
          ),
          GlassDialogButton(
            primary: true,
            label: 'Empty catalogue',
            icon: FontAwesomeIcons.trashCan,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await CommodityCatalog.clear();
    if (!mounted) return;
    _toast('Product catalogue emptied');
    _load();
  }

  // ---------------------------------------------------------------------------
  // Item master import — the go-live shortcut
  // ---------------------------------------------------------------------------

  /// Bulk-load the stocked item master from the shop's own spreadsheet: names,
  /// units, selling prices, reorder levels and barcodes.
  ///
  /// Note this is a different thing from "Import product list" above, which
  /// fills the *reference* catalogue staff pick names from. This one creates
  /// and updates the commodities the till actually sells — but still no stock
  /// and no accounting, which is why it is safe to run at go-live.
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
              'hash and edited references are rejected.',
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, fontSize: 13),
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
              'Existing stock is never changed. Initial stock for each new '
              'item creates an immutable inventory purchase journal.',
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
          style: GoogleFonts.poppins(fontSize: 13, color: GlassLiquidTheme.textSecondary),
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
    final before = existing == null ? null : Product.fromRow(existing.toRow());
    final p = before == null
        ? Product(
            name: '',
            buyingCost: 0,
            limitPrice: 0,
            retailPrice: 0,
            lowStockThreshold: PosConfig
                .instance
                .profile
                .defaultLowStockThreshold
                .toDouble(),
          )
        : Product.fromRow(before.toRow());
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
    // Shared filter text: typing the name on the left drives the catalogue
    // filter on the right; typing on the right only filters (never the form).
    final catalogQuery = TextEditingController();
    DateTime? expiry = p.expiryDate;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final catalogOn = _catalogSize > 0;
          // Two-pane add: the form on the LEFT, the searchable product
          // catalogue on the RIGHT, so the client filters a known product and
          // taps it in.
          final dialogW = catalogOn
              ? (MediaQuery.of(context).size.width - 48).clamp(560.0, 900.0)
              : 440.0;
          final formFields = <Widget>[
            GlassField(
              controller: name,
              label: 'Commodity name',
              autofocus: true,
              onChanged: (v) => catalogQuery.text = v,
            ),
            GlassField(controller: category, label: 'Category'),
            GlassField(
              controller: unit,
              label: 'Unit of measure',
              hint: 'kg, L, bag, pc — leave blank if it does not apply',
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
              GlassField(controller: barcode, label: 'Barcode (scan or type)'),
            _expiryPicker(ctx, expiry, (d) => setD(() => expiry = d)),
          ];
          return GlassDialog(
            width: dialogW,
            icon: FontAwesomeIcons.boxesStacked,
            title: existing == null ? 'Add commodity' : 'Edit commodity',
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
                              children: formFields,
                            ),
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
                                  e.type.isNotEmpty) {
                                category.text = e.type;
                              }
                              setD(() {});
                            },
                          ),
                        ),
                      ],
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ...formFields,
                      Padding(
                        padding: const EdgeInsets.only(top: 8, left: 4),
                        child: Text(
                          'No product list loaded — import your CSV (or load the '
                          'Uganda list) from the Inventory header to filter a '
                          'catalogue while adding.',
                          style: GoogleFonts.poppins(
                            fontSize: 11,
                            color: GlassLiquidTheme.textTertiary,
                          ),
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
                    ..expiryDate = expiry;
                  final err = p.validate();
                  if (err != null) {
                    ScaffoldMessenger.of(
                      ctx,
                    ).showSnackBar(SnackBar(content: Text(err)));
                    return;
                  }
                  final s = Session.instance;
                  if (existing == null) {
                    p.stockCount =
                        double.tryParse(stock.text.replaceAll(',', '')) ?? 0;
                    await InventoryTransactions.addProduct(
                      product: p,
                      operator: s.username,
                    );
                    await PosDatabase.instance.audit(
                      s.username,
                      'product_add',
                      p.name,
                    );
                  } else {
                    await InventoryTransactions.editProduct(
                      before: before!,
                      after: p,
                      operator: s.username,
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
          );
        },
      ),
    );
  }

  /// Expiration date button, sitting at the foot of the form.
  Widget _expiryPicker(
    BuildContext ctx,
    DateTime? expiry,
    void Function(DateTime) onPicked,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: GlassActionButton(
          icon: FontAwesomeIcons.calendarDay,
          label: expiry == null
              ? 'Expiration date (calendar)'
              : DateFormat('dd MMM yyyy').format(expiry),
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
              final why = reason.text.trim().isEmpty
                  ? 'restock'
                  : reason.text.trim();
              await InventoryTransactions.restock(
                product: p,
                quantity: v,
                unitCost: unitCost,
                operator: Session.instance.username,
                reason: why,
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

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// Alt+C to create and Alt+D to delete are Tally's letters. Alt+1 / Alt+2
  /// pick the tab, the same way Alt+digit picks the payment mode on the
  /// terminal — on any screen, Alt+digit switches what you are looking at.
  List<PosAction> get _actions => [
    PosAction(
      activator: kCreateKey,
      label: 'Add product',
      onInvoke: () => _productDialog(),
    ),
    PosAction(
      activator: kFindKey,
      label: 'Search',
      onInvoke: () {
        _search.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _search.text.length,
        );
        _searchFocus.requestFocus();
      },
    ),
    PosAction(activator: kRefreshKey, label: 'Reload', onInvoke: _load),
    PosAction(
      activator: const SingleActivator(LogicalKeyboardKey.keyI, alt: true),
      label: 'Import list',
      onInvoke: _importCommodityList,
    ),
    PosAction(
      activator: kDeleteKey,
      label: 'Empty list',
      onInvoke: _catalogSize == 0 ? null : _clearCatalog,
    ),
    PosAction(
      activator: const SingleActivator(LogicalKeyboardKey.digit1, alt: true),
      label: 'Catalog tab',
      onInvoke: () => _tabs.animateTo(0),
    ),
    PosAction(
      activator: const SingleActivator(LogicalKeyboardKey.digit2, alt: true),
      label: 'Stock flow tab',
      onInvoke: () => _tabs.animateTo(1),
    ),
  ];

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
    return ScreenShortcuts(actions: _actions, child: _buildBody());
  }

  Widget _buildBody() {
    final hasPrinter = PosConfig.instance.profile.barcodeLabelPrinter;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.inventory_2,
        title: 'Inventory',
        pill: '$_stockedItems stocked · $_totalItems catalog items',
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
          GlassActionButton(
            icon: FontAwesomeIcons.fileCsv,
            label: _catalogSize == 0
                ? 'Import product list'
                : 'Product list · $_catalogSize',
            onPressed: _importCommodityList,
          ),
          GlassActionButton(
            icon: FontAwesomeIcons.download,
            label: 'Load Uganda list',
            onPressed: _loadBundledCatalog,
          ),
          if (_catalogSize > 0)
            GlassActionButton(
              icon: FontAwesomeIcons.trashCan,
              label: 'Empty list',
              onPressed: _clearCatalog,
            ),
        ],
      ),
      search: GlassSearchBar(
        controller: _search,
        focusNode: _searchFocus,
        hintText: 'Search commodities...',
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
                Tab(text: 'Commodity Catalog'),
                Tab(text: 'Replenishment Ledger'),
                Tab(text: 'Change History'),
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
                        title: 'No commodities found',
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
                        'Commodity',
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
                ListView(
                  children: [
                    GlassDataTable(
                      columns: const [
                        'Date & time',
                        'Commodity',
                        'Action',
                        'Field',
                        'Previous',
                        'New',
                        'Status',
                        'Operator',
                        'Note',
                      ],
                      rows: [
                        for (final c in _changes)
                          [
                            Text(
                              DateFormat(
                                'dd/MM/yy HH:mm',
                              ).format(DateTime.parse(c['at'] as String)),
                            ),
                            Text(c['product_name'] as String),
                            Text(c['action'] as String),
                            Text(c['field'] as String),
                            Text(c['old_value'] as String),
                            Text(c['new_value'] as String),
                            Text(
                              c['status'] as String,
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: c['status'] == 'attention'
                                    ? GlassLiquidTheme.accentRed
                                    : GlassLiquidTheme.accentGreen,
                              ),
                            ),
                            Text(c['operator'] as String),
                            Text(c['note'] as String),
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

/// The right-hand pane of the add-commodity dialog: a live filter over the
/// product catalogue, in the same glass theme as the form. It shares its
/// [query] with the left "Commodity name" field — typing the name on the left
/// filters here, and typing here filters too, but only *tapping* a result
/// fills the form.
class _CatalogFilterPanel extends StatefulWidget {
  final int catalogSize;
  final TextEditingController query;
  final void Function(CommodityEntry) onPick;

  const _CatalogFilterPanel({
    required this.catalogSize,
    required this.query,
    required this.onPick,
  });

  @override
  State<_CatalogFilterPanel> createState() => _CatalogFilterPanelState();
}

class _CatalogFilterPanelState extends State<_CatalogFilterPanel> {
  List<CommodityEntry> _results = const [];
  bool _loading = false;
  // Crops (MAAIF chemicals) vs animals (NDA veterinary). Agri is planting-first,
  // so crops lead; the manager flips to Veterinary when stocking animal drugs.
  String _domain = 'Crop protection';
  String _last = ' ';

  @override
  void initState() {
    super.initState();
    widget.query.addListener(_onQuery);
    _run('');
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

  void _setDomain(String value) {
    if (_domain == value) return;
    setState(() => _domain = value);
    _last = ' '; // force _run even if the filter text is unchanged
    _run(widget.query.text.trim());
  }

  Widget _domainBtn(String label, String value) {
    final on = _domain == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => _setDomain(value),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on
                ? Colors.white.withOpacity(0.16)
                : Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: on
                  ? Colors.white.withOpacity(0.42)
                  : Colors.white.withOpacity(0.18),
            ),
          ),
          child: Text(
            label,
            style: GoogleFonts.poppins(
              color: on ? GlassLiquidTheme.textPrimary : GlassLiquidTheme.textTertiary,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _run(String text) async {
    setState(() => _loading = true);
    // An empty filter lists the WHOLE catalogue (no cap), so the manager can
    // browse every product — this is the "see all products" behaviour.
    final r = await CommodityCatalog.search(
      text,
      category: _domain,
      limit: null,
    );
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
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.25)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              FaIcon(
                FontAwesomeIcons.seedling,
                size: 13,
                color: GlassLiquidTheme.textSecondary,
              ),
              const SizedBox(width: 8),
              Text(
                'Product catalogue',
                style: GoogleFonts.poppins(
                  color: GlassLiquidTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const Spacer(),
              Text(
                '${widget.catalogSize}',
                style: GoogleFonts.poppins(color: GlassLiquidTheme.textTertiary, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            'Filter — tap a product to fill the form',
            style: GoogleFonts.poppins(color: GlassLiquidTheme.textTertiary, fontSize: 10),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _domainBtn('Crops', 'Crop protection'),
              const SizedBox(width: 8),
              _domainBtn('Veterinary', 'Veterinary'),
            ],
          ),
          const SizedBox(height: 10),
          GlassField(
            controller: widget.query,
            label: 'Filter products',
            hint: 'name, ingredient or type',
          ),
          Expanded(child: _list()),
        ],
      ),
    );
  }

  /// Everything the register (PDF) carries for one product — shown on hover so
  /// the manager can read the full active ingredient, type and pack size.
  String _entryDetails(CommodityEntry e) => [
    e.name,
    if (e.activeIngredient.isNotEmpty)
      'Active ingredient: ${e.activeIngredient}',
    if (e.type.isNotEmpty) 'Type: ${e.type}',
    if (e.packSize.isNotEmpty) 'Pack size: ${e.packSize}',
    if (e.category.isNotEmpty) 'Register: ${e.category}',
  ].join('\n');

  void _showDetails(CommodityEntry e) {
    showDialog<void>(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.circleInfo,
        title: e.label,
        content: Text(
          _entryDetails(e),
          style: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, height: 1.6),
        ),
        actions: [
          GlassDialogButton(
            label: 'Close',
            onPressed: () => Navigator.pop(ctx),
          ),
          GlassDialogButton(
            primary: true,
            label: 'Use product',
            onPressed: () {
              Navigator.pop(ctx);
              widget.onPick(e);
            },
          ),
        ],
      ),
    );
  }

  Widget _list() {
    if (_loading && _results.isEmpty) {
      return const Center(
        child: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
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
          if (e.activeIngredient.isNotEmpty) e.activeIngredient,
          if (e.type.isNotEmpty) e.type,
        ].join(' · ');
        return Tooltip(
          message: _entryDetails(e),
          excludeFromSemantics: false,
          waitDuration: const Duration(milliseconds: 200),
          preferBelow: false,
          padding: const EdgeInsets.all(12),
          margin: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF12141C).withOpacity(0.96),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withOpacity(0.25)),
          ),
          textStyle: GoogleFonts.poppins(
            color: GlassLiquidTheme.textPrimary,
            fontSize: 12,
            height: 1.5,
          ),
          child: ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
            title: Text(
              e.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary, fontSize: 12.5),
            ),
            subtitle: sub.isEmpty
                ? null
                : Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      color: GlassLiquidTheme.textTertiary,
                      fontSize: 10.5,
                    ),
                  ),
            trailing: IconButton(
              tooltip: 'Show product details',
              icon: Icon(
                Icons.info_outline,
                size: 18,
                color: GlassLiquidTheme.textTertiary,
              ),
              onPressed: () => _showDetails(e),
            ),
            onTap: () => widget.onPick(e),
            onLongPress: () => _showDetails(e),
          ),
        );
      },
    );
  }

  Widget _hint(String t) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        t,
        textAlign: TextAlign.center,
        style: GoogleFonts.poppins(color: GlassLiquidTheme.borderSubtle, fontSize: 12),
      ),
    ),
  );
}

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
import '../services/barcode_generator.dart';
import '../services/drug_catalog.dart';
import '../services/item_master_import.dart';
import '../services/ledger.dart';
import '../services/receipt_service.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';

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
  /// so staff pick a name instead of typing it. This is the *reference*
  /// catalogue — it never creates stocked products or prices.
  Future<void> _importDrugList() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.bookMedical,
        title: 'Import drug list',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Loads a reference catalogue staff pick names from while adding '
              'medicines. It never creates stock, prices, batches or expiry.\n\n'
              'Existing catalogue rows are kept; duplicates are skipped.',
              style: GoogleFonts.poppins(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Text(
              'Columns: ${DrugCatalog.template.join(', ')}. '
              'Only the name is required. Common spreadsheet headers '
              '(Brand, Generic, Dosage form, …) are understood.',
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
          dialogTitle: 'Save drug list template',
          fileName: 'drug_list_template.csv',
          type: FileType.custom,
          allowedExtensions: ['csv'],
        );
        if (destination == null) return;
        final path = await DrugCatalog.writeTemplate(destination: destination);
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

    final plan = await DrugCatalog.preview(path);
    if (!mounted) return;
    if (!plan.ok) {
      _toast(plan.error!);
      return;
    }
    await _confirmDrugImport(plan);
  }

  Future<void> _confirmDrugImport(DrugImportPlan plan) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassDialog(
        width: 520,
        icon: FontAwesomeIcons.listCheck,
        title: 'Import ${plan.toAdd} drugs into the catalogue?',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _importTally(
              'New catalogue rows',
              plan.toAdd,
              GlassLiquidTheme.accentGreen,
            ),
            _importTally(
              'Duplicates / blank rows skipped',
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
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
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
                            color: Colors.white54,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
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
    final result = await DrugCatalog.apply(plan);
    if (!mounted) return;
    _toast(result.ok
        ? 'Drug list imported: ${result.imported} added, ${result.skipped} skipped'
        : result.error!);
    _load();
  }

  /// Bulk-load stocked medicines from the pharmacy's own spreadsheet.
  Future<void> _importItemMaster() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.fileImport,
        title: 'Import medicines from a spreadsheet',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Adds genuinely new medicines from CSV. Existing products are '
              'protected reference rows and are never changed or restocked '
              'by import. New rows need batch number and expiry (same as '
              'Add medicine). Initial stock posts to inventory and the books.\n\n'
              'CSV cannot lock cells, so protected rows carry a validation '
              'hash and edited references are rejected.',
              style: GoogleFonts.poppins(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Text(
              'Columns: ${ItemMasterImport.template.join(', ')}. '
              'Name, batch_no and expiry_date are required for new rows.',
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
          dialogTitle: 'Save medicine import template',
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

  Future<void> _confirmItemImport(ItemImportPlan plan) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => GlassDialog(
        width: 520,
        icon: FontAwesomeIcons.listCheck,
        title: 'Import ${plan.toAdd} new medicines?',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _importTally(
              'New medicines to add',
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
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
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
                            color: Colors.white54,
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
              'medicine creates an inventory purchase journal. Blank barcodes '
              'are auto-assigned an in-store EAN-13.',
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
              style: GoogleFonts.poppins(fontSize: 13, color: Colors.white70),
            ),
            Text(
              '$count',
              style: GoogleFonts.poppins(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      );

  void _toast(String m) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(m)));

  String _productSubtitle(Product p) {
    final mode = PosConfig.instance.profile.sellingMode;
    final stockLabel = mode == SellingMode.wholesale
        ? 'Packs ${_money.format(p.packQtyOnHand)}'
        : 'Stock ${_money.format(p.stockCount)}';
    if (mode == SellingMode.wholesale) {
      return 'Pack cost ${_money.format(p.packCost)} · '
          'Pack sale ${_money.format(p.packSalePrice)} · '
          '×${_money.format(p.qtyPerPack)} · $stockLabel';
    }
    if (mode == SellingMode.both) {
      return 'Unit ${_money.format(p.retailPrice)} · '
          'Pack ${_money.format(p.packSalePrice)} · '
          '×${_money.format(p.qtyPerPack)} · $stockLabel';
    }
    return 'Buy ${_money.format(p.buyingCost)} · Limit ${_money.format(p.limitPrice)} · '
        'Retail ${_money.format(p.retailPrice)} · $stockLabel';
  }

  Future<void> _productDialog({Product? existing}) async {
    final mode = PosConfig.instance.profile.sellingMode;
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
    final generic = TextEditingController(text: p.genericName);
    final usage = TextEditingController(text: p.usageText);
    final description = TextEditingController(text: p.description);
    final strengthOther = TextEditingController(
        text: kPharmacyStrengths.contains(p.strength) ? '' : p.strength);
    final formOther = TextEditingController(
        text: kPharmacyForms.contains(p.form) ? '' : p.form);
    var strengthPick = p.strength.isEmpty
        ? null
        : (kPharmacyStrengths.contains(p.strength) ? p.strength : 'Other');
    var formPick = p.form.isEmpty
        ? null
        : (kPharmacyForms.contains(p.form) ? p.form : 'Other');
    final buying = TextEditingController(
        text: existing == null ? '' : p.buyingCost.toString());
    final limit = TextEditingController(
        text: existing == null ? '' : p.limitPrice.toString());
    final retail = TextEditingController(
        text: existing == null ? '' : p.retailPrice.toString());
    final packCost = TextEditingController(
        text: existing == null || p.packCost == 0 ? '' : p.packCost.toString());
    final packSale = TextEditingController(
        text: existing == null || p.packSalePrice == 0
            ? ''
            : p.packSalePrice.toString());
    final qtyPerPack = TextEditingController(
        text: existing == null ? '1' : p.qtyPerPack.toString());
    final packQty = TextEditingController();
    final stock = TextEditingController(
        text: existing == null ? '' : p.stockCount.toString());
    final threshold =
        TextEditingController(text: p.lowStockThreshold.toString());
    final barcode = TextEditingController(text: p.barcode ?? '');
    final batch = TextEditingController(text: p.batchNo);
    final supplier = TextEditingController(text: p.supplier);
    final reorderQty = TextEditingController(
        text: p.reorderQty == 0 ? '' : p.reorderQty.toString());
    final catalogQuery = TextEditingController();
    DateTime? expiry = p.expiryDate;
    final allStaffIds = _staff.map((s) => s['id'] as int).toList();
    final allowed = <int>{
      ...(p.salesLedger.isEmpty ? allStaffIds : p.salesLedger)
    };

    void syncUnitFromPack(StateSetter setD) {
      final qpp = double.tryParse(qtyPerPack.text.replaceAll(',', '')) ?? 0;
      final pc = double.tryParse(packCost.text.replaceAll(',', '')) ?? 0;
      final ps = double.tryParse(packSale.text.replaceAll(',', '')) ?? 0;
      if (qpp <= 0) return;
      if (pc > 0) buying.text = (pc / qpp).toStringAsFixed(2);
      if (ps > 0) {
        retail.text = (ps / qpp).toStringAsFixed(2);
        if (limit.text.trim().isEmpty) {
          limit.text = buying.text;
        }
      }
      setD(() {});
    }

    void syncPackFromUnit(StateSetter setD) {
      final qpp = double.tryParse(qtyPerPack.text.replaceAll(',', '')) ?? 0;
      final uc = double.tryParse(buying.text.replaceAll(',', '')) ?? 0;
      final us = double.tryParse(retail.text.replaceAll(',', '')) ?? 0;
      if (qpp <= 0) return;
      if (uc > 0) packCost.text = (uc * qpp).toStringAsFixed(2);
      if (us > 0) packSale.text = (us * qpp).toStringAsFixed(2);
      setD(() {});
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) {
          final catalogOn = _catalogSize > 0;
          final dialogW =
              (MediaQuery.of(context).size.width - 48).clamp(720.0, 980.0);

          Widget pane({required String title, required List<Widget> children}) {
            return Container(
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.04),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withOpacity(0.18)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: Text(
                      title,
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const Divider(height: 1, color: Colors.white12),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: children,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          final detailFields = <Widget>[
            if (PosConfig.instance.profile.barcodeScanner ||
                PosConfig.instance.profile.barcodeLabelPrinter)
              GlassField(controller: barcode, label: 'Barcode (scan or type)'),
            GlassField(
                controller: name,
                label: 'Product name',
                autofocus: true,
                onChanged: (v) => catalogQuery.text = v),
            GlassDropdown<String>(
              label: 'Quantity Mg (strength)',
              value: strengthPick != null &&
                      kPharmacyStrengths.contains(strengthPick)
                  ? strengthPick
                  : null,
              items: [
                for (final o in kPharmacyStrengths)
                  DropdownMenuItem(value: o, child: Text(o)),
              ],
              onChanged: (v) => setD(() => strengthPick = v),
            ),
            if (strengthPick == 'Other')
              GlassField(
                  controller: strengthOther, label: 'Strength (e.g. 750 mg)'),
            GlassDropdown<String>(
              label: 'Tab / dosage form',
              value: formPick != null && kPharmacyForms.contains(formPick)
                  ? formPick
                  : null,
              items: [
                for (final o in kPharmacyForms)
                  DropdownMenuItem(value: o, child: Text(o)),
              ],
              onChanged: (v) => setD(() => formPick = v),
            ),
            if (formPick == 'Other')
              GlassField(controller: formOther, label: 'Dosage form'),
            GlassField(controller: generic, label: 'Generic'),
            GlassField(controller: usage, label: 'Usage'),
            GlassField(controller: description, label: 'Description'),
            GlassField(controller: category, label: 'Category'),
            GlassField(controller: batch, label: 'Batch No (required)'),
            _expiryPicker(ctx, expiry, (d) => setD(() => expiry = d)),
            GlassField(
                controller: threshold,
                label: 'Reorder on (low stock threshold)',
                keyboardType: TextInputType.number),
            GlassField(
                controller: reorderQty,
                label: 'Reorder quantity (blank = auto)',
                keyboardType: TextInputType.number),
            _salesLedgerPicker(allStaffIds, allowed, setD),
          ];

          final priceFields = <Widget>[
            if (existing == null) ...[
              if (mode.showsPackPricing)
                GlassField(
                    controller: packQty,
                    label: 'Initial quantity (packs)',
                    keyboardType: TextInputType.number),
              if (mode == SellingMode.retail || mode == SellingMode.both)
                GlassField(
                    controller: stock,
                    label: mode == SellingMode.both
                        ? 'Initial quantity (units) — or leave blank if packs set'
                        : 'Initial quantity (units)',
                    keyboardType: TextInputType.number),
            ],
            if (mode.showsPackPricing) ...[
              GlassField(
                  controller: qtyPerPack,
                  label: 'Qty per pack',
                  keyboardType: TextInputType.number,
                  onChanged: (_) => syncUnitFromPack(setD)),
              GlassField(
                  controller: packCost,
                  label: 'Pack cost',
                  keyboardType: TextInputType.number,
                  onChanged: (_) => syncUnitFromPack(setD)),
              GlassField(
                  controller: packSale,
                  label: 'Pack sale price',
                  keyboardType: TextInputType.number,
                  onChanged: (_) => syncUnitFromPack(setD)),
            ],
            if (mode.showsUnitPricing) ...[
              GlassField(
                  controller: buying,
                  label: 'Unit cost',
                  keyboardType: TextInputType.number,
                  onChanged: mode.showsPackPricing
                      ? (_) => syncPackFromUnit(setD)
                      : null),
              GlassField(
                  controller: retail,
                  label: 'Unit sale price',
                  keyboardType: TextInputType.number,
                  onChanged: mode.showsPackPricing
                      ? (_) => syncPackFromUnit(setD)
                      : null),
              GlassField(
                  controller: limit,
                  label: 'Limit price (floor)',
                  keyboardType: TextInputType.number),
            ] else
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Unit cost and unit sale are derived from pack ÷ qty per pack '
                  'for books and COGS.',
                  style: GoogleFonts.poppins(
                      fontSize: 11, color: Colors.white.withOpacity(0.55)),
                ),
              ),
            GlassField(controller: supplier, label: 'Supplier'),
            if (!catalogOn)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Tip: import a drug list from Inventory to fill name, generic, '
                  'strength and form from the catalogue.',
                  style: GoogleFonts.poppins(
                      fontSize: 11, color: Colors.white.withOpacity(0.45)),
                ),
              ),
          ];

          return GlassDialog(
            width: dialogW,
            icon: FontAwesomeIcons.boxesStacked,
            title: existing == null ? 'Add medicine' : 'Edit medicine',
            content: SizedBox(
              height: catalogOn ? 560 : 480,
              child: Column(
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: pane(
                            title: 'Product details',
                            children: detailFields,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: pane(
                            title: 'Pricing details',
                            children: priceFields,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (catalogOn) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 160,
                      child: _CatalogFilterPanel(
                        catalogSize: _catalogSize,
                        query: catalogQuery,
                        onPick: (e) {
                          name.text = e.label;
                          if (e.genericName.isNotEmpty) {
                            generic.text = e.genericName;
                          }
                          if (e.category.isNotEmpty) {
                            category.text = e.category;
                          }
                          if (e.strength.isNotEmpty) {
                            if (kPharmacyStrengths.contains(e.strength)) {
                              strengthPick = e.strength;
                              strengthOther.clear();
                            } else {
                              strengthPick = 'Other';
                              strengthOther.text = e.strength;
                            }
                          }
                          if (e.form.isNotEmpty) {
                            if (kPharmacyForms.contains(e.form)) {
                              formPick = e.form;
                              formOther.clear();
                            } else {
                              formPick = 'Other';
                              formOther.text = e.form;
                            }
                          }
                          setD(() {});
                        },
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              GlassDialogButton(
                  label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
              GlassDialogButton(
                primary: true,
                label: 'Save',
                icon: FontAwesomeIcons.floppyDisk,
                onPressed: () async {
                  final resolvedStrength = strengthPick == 'Other'
                      ? strengthOther.text.trim()
                      : (strengthPick ?? '').trim();
                  final resolvedForm = formPick == 'Other'
                      ? formOther.text.trim()
                      : (formPick ?? '').trim();
                  final qpp =
                      double.tryParse(qtyPerPack.text.replaceAll(',', '')) ??
                          1;
                  var unitCost =
                      double.tryParse(buying.text.replaceAll(',', '')) ?? 0;
                  var unitSale =
                      double.tryParse(retail.text.replaceAll(',', '')) ?? 0;
                  var unitLimit =
                      double.tryParse(limit.text.replaceAll(',', '')) ?? 0;
                  var pCost =
                      double.tryParse(packCost.text.replaceAll(',', '')) ?? 0;
                  var pSale =
                      double.tryParse(packSale.text.replaceAll(',', '')) ?? 0;

                  if (mode == SellingMode.wholesale) {
                    if (qpp > 0) {
                      unitCost = pCost / qpp;
                      unitSale = pSale / qpp;
                      unitLimit = unitCost;
                    }
                  } else if (mode == SellingMode.retail) {
                    pCost = unitCost * (qpp <= 0 ? 1 : qpp);
                    pSale = unitSale * (qpp <= 0 ? 1 : qpp);
                  } else {
                    // Both: fill any missing side from the other.
                    if (qpp > 0) {
                      if (pCost > 0 && unitCost <= 0) unitCost = pCost / qpp;
                      if (pSale > 0 && unitSale <= 0) unitSale = pSale / qpp;
                      if (unitCost > 0 && pCost <= 0) pCost = unitCost * qpp;
                      if (unitSale > 0 && pSale <= 0) pSale = unitSale * qpp;
                      if (unitLimit <= 0) unitLimit = unitCost;
                    }
                  }

                  p
                    ..name = name.text
                    ..category = category.text
                    ..genericName = generic.text
                    ..strength = resolvedStrength
                    ..form = resolvedForm
                    ..usageText = usage.text
                    ..description = description.text
                    ..buyingCost = unitCost
                    ..limitPrice = unitLimit
                    ..retailPrice = unitSale
                    ..qtyPerPack = qpp <= 0 ? 1 : qpp
                    ..packCost = pCost
                    ..packSalePrice = pSale
                    ..lowStockThreshold = double.tryParse(threshold.text) ??
                        PosConfig.instance.profile.defaultLowStockThreshold
                            .toDouble()
                    ..barcode = barcode.text.trim().isEmpty
                        ? null
                        : barcode.text.trim()
                    ..batchNo = batch.text.trim()
                    ..reorderQty =
                        double.tryParse(reorderQty.text.replaceAll(',', '')) ??
                            0
                    ..supplier = supplier.text.trim()
                    ..expiryDate = expiry
                    ..salesLedger = allowed.length == allStaffIds.length
                        ? []
                        : (allowed.toList()..sort());
                  final err = p.validate(mode: mode);
                  if (err != null) {
                    ScaffoldMessenger.of(ctx)
                        .showSnackBar(SnackBar(content: Text(err)));
                    return;
                  }
                  final d = await PosDatabase.instance.db;
                  final s = Session.instance;
                  if (existing == null) {
                    final packs =
                        double.tryParse(packQty.text.replaceAll(',', '')) ?? 0;
                    final units =
                        double.tryParse(stock.text.replaceAll(',', '')) ?? 0;
                    if (mode == SellingMode.wholesale) {
                      p.stockCount = packs * p.qtyPerPack;
                    } else if (mode == SellingMode.both && packs > 0) {
                      p.stockCount = packs * p.qtyPerPack + units;
                    } else {
                      p.stockCount = units;
                    }
                    final barcodeCode =
                        await BarcodeGenerator.ensure(d, p.barcode);
                    p.barcode = barcodeCode;
                    final row = p.toRow()
                      ..['active'] = 1
                      ..['barcode'] = barcodeCode
                      ..['created_at'] = DateTime.now().toIso8601String();
                    final id = await d.insert('products', row);
                    int? journalEntryId;
                    // Books always value stock in units × unit cost.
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
                      journalEntryId = await Ledger.postStockPurchase(
                        value: p.stockCount * p.buyingCost,
                        memo: 'initial stock ${p.name}',
                        operator: s.username,
                      );
                    }
                    await d.insert('product_changes', {
                      'product_id': id,
                      'at': DateTime.now().toIso8601String(),
                      'operator': s.username,
                      'action': 'product_add',
                      'field': 'stock_count',
                      'old_value': '0',
                      'new_value': p.stockCount.toString(),
                      'quantity': p.stockCount,
                      'unit_cost': p.buyingCost,
                      'journal_entry_id': journalEntryId,
                      'status': 'recorded',
                      'note': 'Add medicine',
                    });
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
                  color: Colors.white, fontWeight: FontWeight.w600)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'who may sell this medicine — all selected by default',
              style: GoogleFonts.poppins(
                  fontSize: 11, color: Colors.white.withOpacity(0.5)),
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
                labelStyle: const TextStyle(color: Colors.white),
                backgroundColor: Colors.white.withOpacity(0.08),
                selectedColor: GlassLiquidTheme.accentTeal.withOpacity(0.35),
                checkmarkColor: Colors.white,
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
    final mode = PosConfig.instance.profile.sellingMode;
    final byPack = mode == SellingMode.wholesale;
    final volume = TextEditingController();
    final cost = TextEditingController(
      text: byPack
          ? (p.packCost > 0 ? p.packCost : p.buyingCost * p.qtyPerPack)
              .toString()
          : p.buyingCost.toString(),
    );
    final reason = TextEditingController(text: 'restock');
    await showDialog(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.boxOpen,
        title: 'Restock ${p.name}',
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          GlassField(
              controller: volume,
              label: byPack ? 'Packs added' : 'Units added',
              autofocus: true,
              keyboardType: TextInputType.number),
          GlassField(
              controller: cost,
              label: byPack ? 'Pack buying cost' : 'Unit buying cost',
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
              final entered =
                  double.tryParse(volume.text.replaceAll(',', '')) ?? 0;
              if (entered <= 0) return;
              final qpp = p.qtyPerPack <= 0 ? 1.0 : p.qtyPerPack;
              final enteredCost =
                  double.tryParse(cost.text.replaceAll(',', '')) ??
                      (byPack ? p.packCost : p.buyingCost);
              // Books & stock_moves always record units × unit cost.
              final unitsAdded = byPack ? entered * qpp : entered;
              final unitCost = byPack ? enteredCost / qpp : enteredCost;
              final packCost = unitCost * qpp;
              final d = await PosDatabase.instance.db;
              await d.rawUpdate(
                'UPDATE products SET stock_count = stock_count + ?, '
                'buying_cost = ?, pack_cost = ? WHERE id = ?',
                [unitsAdded, unitCost, packCost, p.id],
              );
              await d.insert('stock_moves', {
                'product_id': p.id,
                'flow': 'in',
                'volume': unitsAdded,
                'unit_cost': unitCost,
                'operator': Session.instance.username,
                'reason':
                    reason.text.trim().isEmpty ? 'restock' : reason.text.trim(),
                'at': DateTime.now().toIso8601String(),
              });
              final journalEntryId = await Ledger.postStockPurchase(
                value: unitsAdded * unitCost,
                memo: 'restock ${p.name}',
                operator: Session.instance.username,
              );
              await d.insert('product_changes', {
                'product_id': p.id,
                'at': DateTime.now().toIso8601String(),
                'operator': Session.instance.username,
                'action': 'restock',
                'field': 'stock_count',
                'old_value': p.stockCount.toString(),
                'new_value': (p.stockCount + unitsAdded).toString(),
                'quantity': unitsAdded,
                'unit_cost': unitCost,
                'journal_entry_id': journalEntryId,
                'status': 'recorded',
                'note': reason.text.trim().isEmpty
                    ? 'restock'
                    : reason.text.trim(),
              });
              await PosDatabase.instance.audit(Session.instance.username,
                  'restock', '${p.name} +$unitsAdded units');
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
        title: 'Inventory Vouchers',
        pill: '${_products.length} medicines',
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
                ? 'Import drug list'
                : 'Drug list · $_catalogSize',
            onPressed: _importDrugList,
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
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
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
                    subtitle:
                        'Add a medicine or import the item master to begin.',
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
                        title: p.displayStrengthForm.isEmpty
                            ? p.name
                            : '${p.name} · ${p.displayStrengthForm}',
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
                            const GlassChip(
                                label: 'EXPIRED — CANNOT SELL',
                                color: GlassLiquidTheme.accentRed),
                          if (p.genericName.isNotEmpty)
                            GlassChip(
                                label: p.genericName,
                                color: GlassLiquidTheme.accentBlue)
                          else if (p.tag.isNotEmpty)
                            GlassChip(
                                label: p.tag,
                                color: GlassLiquidTheme.accentBlue),
                          if (p.lowStock)
                            const GlassChip(
                                label: 'LOW',
                                color: GlassLiquidTheme.accentOrange),
                          if (!p.sellableByAll)
                            GlassChip(
                                label:
                                    'LEDGER · ${p.salesLedger.length} staff',
                                color: GlassLiquidTheme.accentBlue),
                        ],
                        subtitle: _productSubtitle(p),
                        trailing: Wrap(
                          spacing: 0,
                          runSpacing: 0,
                          alignment: WrapAlignment.end,
                          children: [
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
                          ],
                        ),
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
          const FaIcon(FontAwesomeIcons.bookMedical,
              size: 13, color: Colors.white70),
          const SizedBox(width: 8),
          Text('Drug catalogue',
              style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
          const Spacer(),
          Text('${widget.catalogSize}',
              style: GoogleFonts.poppins(color: Colors.white38, fontSize: 11)),
        ]),
        const SizedBox(height: 2),
        Text('Filter — tap a drug to fill the form',
            style: GoogleFonts.poppins(color: Colors.white38, fontSize: 10)),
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
              style: GoogleFonts.poppins(color: Colors.white, fontSize: 12.5)),
          subtitle: sub.isEmpty
              ? null
              : Text(sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                      color: Colors.white38, fontSize: 10.5)),
          trailing: const Icon(Icons.add_circle_outline,
              size: 18, color: Colors.white54),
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
              style: GoogleFonts.poppins(color: Colors.white24, fontSize: 12)),
        ),
      );
}

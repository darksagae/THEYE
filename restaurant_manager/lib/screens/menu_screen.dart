import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/restaurant_manager_database.dart';

class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key});

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  final _db = RestaurantDatabase.instance;

  List<Map<String, Object?>> _items = const [];
  List<Map<String, Object?>> _departments = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await _db.menu(availableOnly: false);
    final departments = await _db.departments();
    if (!mounted) return;
    setState(() {
      _items = items;
      _departments = departments;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final price = TextEditingController();
    final category = TextEditingController(text: 'general');
    // Null means sold everywhere. A bar that also sells crisps should not be
    // made to file them, and a house with one department is never asked.
    int? departmentId;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Add dish',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassInputField(controller: name, labelText: 'Name'),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            GlassInputField(
              controller: price,
              labelText: 'Price',
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            GlassInputField(controller: category, labelText: 'Category'),
            if (_departments.length > 1) ...[
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              StatefulBuilder(
                builder: (context, setLocal) => DropdownButtonFormField<int?>(
                  initialValue: departmentId,
                  decoration: const InputDecoration(
                    labelText: 'Department',
                    helperText: 'Leave as Everywhere to sell it in all of them',
                  ),
                  items: [
                    const DropdownMenuItem(child: Text('Everywhere')),
                    for (final d in _departments)
                      DropdownMenuItem(
                        value: d['id'] as int,
                        child: Text((d['name'] ?? '') as String),
                      ),
                  ],
                  onChanged: (v) => setLocal(() => departmentId = v),
                ),
              ),
            ],
          ],
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          GlassDialogButton(
            label: 'Add',
            primary: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await _db.addMenuItem(
        name.text,
        double.tryParse(price.text.trim()) ?? -1,
        category: category.text.trim().isEmpty
            ? 'general'
            : category.text.trim(),
        departmentId: departmentId,
      );
      final d = await _db.db;
      await PosCoreSchema.audit(
        d,
        operator: Session.instance.username,
        action: 'add-menu-item',
        details: name.text.trim(),
      );
      await _load();
    } on ArgumentError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.message.toString())));
      }
    }
  }

  /// Puts a picture on a dish, or takes it off.
  ///
  /// Optional throughout: nothing requires one and nothing nags for one. A
  /// dish without a picture shows its initials, which at least tells one row
  /// from the next -- a repeated grey placeholder does not.
  Future<void> _setPicture(Map<String, Object?> item) async {
    final picked = await FilePicker.platform.pickFiles(type: FileType.image);
    final path = picked?.files.single.path;
    if (path == null) return;

    // Copied into the house's own folder rather than referenced where it was
    // picked from: a path into somebody's Downloads stops working the moment
    // the file is tidied away.
    final stored = await PhotoStore.import(
      sourcePath: path,
      basename: 'dish_${item['id']}',
    );
    if (stored == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('That is not a picture this can show. '
                'Use a JPG, PNG or WebP.'),
          ),
        );
      }
      return;
    }
    await _db.setMenuItemImage(item['id'] as int, stored);
    await _load();
  }

  Future<void> _clearPicture(Map<String, Object?> item) async {
    await PhotoStore.removeFor('dish_${item['id']}');
    await _db.setMenuItemImage(item['id'] as int, null);
    await _load();
  }

  /// "86" — the kitchen's word for having run out.
  ///
  /// The alternative staff have had until now is deleting the dish and
  /// retyping it in the morning, which loses its price, its category and every
  /// report that ever mentioned it. This is a flag, and it is reversible in
  /// one tap when the delivery arrives.
  Future<void> _toggleAvailable(Map<String, Object?> item) async {
    final id = item['id'] as int;
    final nowAvailable = ((item['available'] ?? 0) as int) == 0;
    await _db.setMenuItemAvailable(id, nowAvailable);
    final d = await _db.db;
    await PosCoreSchema.audit(
      d,
      operator: Session.instance.username,
      action: nowAvailable ? 'menu-item-back-on' : 'menu-item-86',
      details: (item['name'] ?? '') as String,
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final off = _items.where((m) => m['available'] == 0).length;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.restaurant_menu,
        title: 'Menu',
        pill: _loading
            ? null
            : off == 0
            ? '${_items.length}'
            : '${_items.length}  \u00b7  $off off',
        actions: [
          GlassActionButton(icon: Icons.add, label: 'Add dish', onPressed: _add),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
          ? const GlassEmptyState(
              icon: Icons.restaurant_menu_outlined,
              title: 'The menu is empty',
              subtitle: 'Add the first dish to start taking orders.',
            )
          : GlassDataTable(
              columns: const ['', 'Dish', 'Category', 'Price', 'On the menu', ''],
              rows: [
                for (final m in _items)
                  _row(m),
              ],
            ),
    );
  }

  List<Widget> _row(Map<String, Object?> m) {
    final on = ((m['available'] ?? 0) as int) == 1;
    final struck = on ? null : TextDecoration.lineThrough;
    return [
      // Tapping the picture is how you set or change it. A separate button
      // per row would crowd a table that already carries five columns.
      InkWell(
        onTap: () => _setPicture(m),
        onLongPress: (m['image_path'] as String?) == null
            ? null
            : () => _clearPicture(m),
        child: PictureTile(
          name: (m['name'] ?? '') as String,
          path: m['image_path'] as String?,
          size: 36,
        ),
      ),
      Text(
        (m['name'] ?? '') as String,
        style: TextStyle(
          decoration: struck,
          color: on
              ? GlassLiquidTheme.textPrimary
              : GlassLiquidTheme.textTertiary,
        ),
      ),
      Text((m['category'] ?? '') as String),
      Text(((m['price'] ?? 0) as num).toStringAsFixed(0)),
      GlassChip(
        label: on ? 'On' : '86',
        color: on ? GlassLiquidTheme.success : GlassLiquidTheme.accentOrange,
      ),
      GlassActionButton(
        icon: on ? Icons.remove_circle_outline : Icons.add_circle_outline,
        label: on ? '86 it' : 'Back on',
        onPressed: () => _toggleAvailable(m),
      ),
    ];
  }
}

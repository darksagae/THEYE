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
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await _db.menu(availableOnly: false);
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final price = TextEditingController();
    final category = TextEditingController(text: 'general');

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

  @override
  Widget build(BuildContext context) {
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.restaurant_menu,
        title: 'Menu',
        pill: _loading ? null : '${_items.length}',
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
              columns: const ['Dish', 'Category', 'Price', 'Available'],
              rows: [
                for (final m in _items)
                  [
                    Text((m['name'] ?? '') as String),
                    Text((m['category'] ?? '') as String),
                    Text(((m['price'] ?? 0) as num).toStringAsFixed(0)),
                    Text(((m['available'] ?? 0) as int) == 1 ? 'yes' : 'no'),
                  ],
              ],
            ),
    );
  }
}

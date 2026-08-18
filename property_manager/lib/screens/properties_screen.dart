import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/property_manager_database.dart';

/// Properties, their units, and who is in them.
class PropertiesScreen extends StatefulWidget {
  const PropertiesScreen({super.key});

  @override
  State<PropertiesScreen> createState() => _PropertiesScreenState();
}

class _PropertiesScreenState extends State<PropertiesScreen> {
  final _db = PropertyDatabase.instance;

  List<Map<String, Object?>> _rows = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await _db.db;
    final rows = await d.rawQuery('''
      SELECT p.name AS property, u.id AS unit_id, u.label AS unit, u.rent,
             (SELECT t.name FROM leases l
                JOIN tenants t ON t.id = l.tenant_id
               WHERE l.unit_id = u.id AND l.active = 1 LIMIT 1) AS tenant
      FROM properties p
      LEFT JOIN units u ON u.property_id = p.id
      ORDER BY p.name, u.label
    ''');
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  Future<void> _addProperty() async {
    final name = TextEditingController();
    final address = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Add property',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlassInputField(controller: name, labelText: 'Name'),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            GlassInputField(controller: address, labelText: 'Address'),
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
      await _db.addProperty(name.text, address: address.text);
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
    final occupied = _rows.where((r) => r['tenant'] != null).length;
    final units = _rows.where((r) => r['unit_id'] != null).length;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.apartment,
        title: 'Properties',
        pill: _loading ? null : '$occupied/$units occupied',
        actions: [
          GlassActionButton(
            icon: Icons.add,
            label: 'Add property',
            onPressed: _addProperty,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _rows.isEmpty
          ? const GlassEmptyState(
              icon: Icons.apartment_outlined,
              title: 'No properties yet',
            )
          : GlassDataTable(
              columns: const ['Property', 'Unit', 'Rent', 'Tenant'],
              rows: [
                for (final r in _rows)
                  [
                    Text((r['property'] ?? '') as String),
                    Text((r['unit'] ?? '—') as String),
                    Text(((r['rent'] ?? 0) as num).toStringAsFixed(0)),
                    Text((r['tenant'] ?? 'vacant') as String),
                  ],
              ],
            ),
    );
  }
}

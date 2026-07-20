import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../db/produce_database.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';
import 'truck_entry_screen.dart';

/// Every registered truck, saved with its full table — viewable any time.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  List<Map<String, dynamic>> _trucks = [];
  String _filter = '';

  Future<void> _load() async {
    final d = await ProduceDatabase.instance.db;
    final rows = await d.rawQuery('''
      SELECT t.*, COUNT(b.id) bags, COALESCE(SUM(b.kg),0) kg
      FROM trucks t LEFT JOIN bag_weights b ON b.truck_id = t.id
      WHERE t.status = 'registered'
        ${_filter.isEmpty ? '' : "AND (t.truck_plate LIKE '%$_filter%' OR t.seller LIKE '%$_filter%' OR t.buyer LIKE '%$_filter%')"}
      GROUP BY t.id ORDER BY t.registered_at DESC''');
    setState(() => _trucks = rows);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final money = NumberFormat('#,##0');
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.local_shipping,
        title: 'Registered trucks',
        pill: '${_trucks.length} trucks',
      ),
      search: GlassSearchBar(
        hintText: 'Search plate, seller or buyer...',
        onChanged: (v) {
          _filter = v.replaceAll("'", '');
          _load();
        },
      ),
      child: _trucks.isEmpty
          ? const GlassEmptyState(
              icon: FontAwesomeIcons.truck,
              title: 'No registered trucks',
              subtitle: 'Trucks appear here once weighing is completed',
            )
          : ListView.builder(
              itemCount: _trucks.length,
              itemBuilder: (_, i) {
                final t = _trucks[i];
                final offloading = t['kind'] == 'offloading';
                return GlassListCard(
                  icon: offloading
                      ? FontAwesomeIcons.truckRampBox
                      : FontAwesomeIcons.truckFast,
                  iconColor: offloading
                      ? GlassLiquidTheme.accentGreen
                      : GlassLiquidTheme.accentOrange,
                  title:
                      '${t['truck_plate']} · ${t['seller']} → ${t['buyer']}',
                  chips: [
                    GlassChip(
                      label: (t['kind'] as String).toUpperCase(),
                      color: offloading
                          ? GlassLiquidTheme.accentGreen
                          : GlassLiquidTheme.accentOrange,
                    ),
                  ],
                  subtitle: '${t['commodity']} · '
                      '${t['bags']} bags · ${money.format(t['kg'] as num)} kg · '
                      '${DateFormat('dd MMM yyyy').format(DateTime.parse(t['registered_at'] as String))}',
                  trailing: const Icon(Icons.visibility),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => TruckEntryScreen(
                              truckId: t['id'] as int, readOnly: true))),
                );
              },
            ),
    );
  }
}

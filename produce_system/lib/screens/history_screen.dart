import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/produce_database.dart';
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
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('Registered trucks',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(width: 16),
          Expanded(
            child: TextField(
              onChanged: (v) {
                _filter = v.replaceAll("'", '');
                _load();
              },
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search plate, seller or buyer…',
                  border: OutlineInputBorder()),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: ListView.builder(
            itemCount: _trucks.length,
            itemBuilder: (_, i) {
              final t = _trucks[i];
              return Card(
                child: ListTile(
                  leading: Icon(
                      t['kind'] == 'offloading'
                          ? Icons.download
                          : Icons.upload,
                      color: t['kind'] == 'offloading'
                          ? Colors.greenAccent
                          : Colors.orangeAccent),
                  title: Text(
                      '${t['truck_plate']} · ${t['seller']} → ${t['buyer']}'),
                  subtitle: Text(
                      '${(t['kind'] as String).toUpperCase()} · ${t['commodity']} · '
                      '${t['bags']} bags · ${money.format(t['kg'] as num)} kg · '
                      '${DateFormat('dd MMM yyyy').format(DateTime.parse(t['registered_at'] as String))}'),
                  trailing: const Icon(Icons.visibility),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => TruckEntryScreen(
                              truckId: t['id'] as int, readOnly: true))),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

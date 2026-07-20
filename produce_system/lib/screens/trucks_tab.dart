import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/produce_database.dart';
import '../models/models.dart';
import 'truck_entry_screen.dart';

/// Offloading and Onloading share this tab — the same weighing workflow in
/// opposite directions. Open trucks continue where they stopped; registered
/// trucks are viewable from History.
class TrucksTab extends StatefulWidget {
  final String kind; // 'offloading' | 'onloading'
  const TrucksTab({super.key, required this.kind});

  @override
  State<TrucksTab> createState() => _TrucksTabState();
}

class _TrucksTabState extends State<TrucksTab> {
  List<Map<String, dynamic>> _open = [];

  Future<void> _load() async {
    final d = await ProduceDatabase.instance.db;
    final rows = await d.query('trucks',
        where: "kind = ? AND status = 'open'",
        whereArgs: [widget.kind],
        orderBy: 'started_at DESC');
    setState(() => _open = rows);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _newTruck() async {
    final plate = TextEditingController();
    final seller = TextEditingController();
    final buyer = TextEditingController();
    final commodity = TextEditingController();
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('New ${widget.kind} truck'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: plate,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Truck plate')),
          TextField(
              controller: seller,
              decoration:
                  const InputDecoration(labelText: 'Seller (farmer)')),
          TextField(
              controller: buyer,
              decoration: const InputDecoration(labelText: 'Buyer')),
          TextField(
              controller: commodity,
              decoration: const InputDecoration(
                  labelText: 'Commodity (e.g. maize, beans)')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              if (plate.text.trim().isEmpty ||
                  seller.text.trim().isEmpty ||
                  buyer.text.trim().isEmpty) {
                return;
              }
              final d = await ProduceDatabase.instance.db;
              final id = await d.insert('trucks', {
                'kind': widget.kind,
                'truck_plate': plate.text.trim().toUpperCase(),
                'seller': seller.text.trim(),
                'buyer': buyer.text.trim(),
                'commodity': commodity.text.trim(),
                'operator': Session.instance.username,
                'started_at': DateTime.now().toIso8601String(),
              });
              await ProduceDatabase.instance.audit(Session.instance.username,
                  'truck_open', '${widget.kind} ${plate.text.trim()}');
              if (ctx.mounted) Navigator.pop(ctx);
              if (!mounted) return;
              await Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => TruckEntryScreen(truckId: id)));
              _load();
            },
            child: const Text('Start weighing'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(
              widget.kind == 'offloading'
                  ? 'Offloading — goods coming in'
                  : 'Onloading — goods going out',
              style:
                  const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const Spacer(),
          FilledButton.icon(
              onPressed: _newTruck,
              icon: const Icon(Icons.local_shipping),
              label: const Text('New truck')),
        ]),
        const SizedBox(height: 10),
        Expanded(
          child: _open.isEmpty
              ? const Center(
                  child: Text('No open trucks — start one to begin weighing',
                      style: TextStyle(color: Colors.white38)))
              : ListView.builder(
                  itemCount: _open.length,
                  itemBuilder: (_, i) {
                    final t = _open[i];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.local_shipping),
                        title: Text(
                            '${t['truck_plate']} · ${t['seller']} → ${t['buyer']}'),
                        subtitle: Text(
                            '${t['commodity']} · started ${DateFormat('dd MMM HH:mm').format(DateTime.parse(t['started_at'] as String))} · ${t['operator']}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => TruckEntryScreen(
                                      truckId: t['id'] as int)));
                          _load();
                        },
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

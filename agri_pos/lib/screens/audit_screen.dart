import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../db/pos_database.dart';

class AuditScreen extends StatefulWidget {
  const AuditScreen({super.key});

  @override
  State<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends State<AuditScreen> {
  List<Map<String, dynamic>> _rows = [];

  Future<void> _load() async {
    final d = await PosDatabase.instance.db;
    final rows = await d.query('audit_log', orderBy: 'at DESC', limit: 500);
    setState(() => _rows = rows);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('Audit Ledger',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const Spacer(),
          IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: ListView.builder(
            itemCount: _rows.length,
            itemBuilder: (_, i) {
              final r = _rows[i];
              return ListTile(
                dense: true,
                leading: const Icon(Icons.circle, size: 8),
                title: Text('${r['action']} — ${r['details']}'),
                subtitle: Text(
                    '${DateFormat('dd MMM yyyy HH:mm:ss').format(DateTime.parse(r['at'] as String))} · ${r['operator']}'),
              );
            },
          ),
        ),
      ]),
    );
  }
}

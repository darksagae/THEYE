import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../db/pos_database.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';

class AuditScreen extends StatefulWidget {
  const AuditScreen({super.key});

  @override
  State<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends State<AuditScreen> {
  List<Map<String, dynamic>> _rows = [];
  String _filter = '';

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

  List<Map<String, dynamic>> get _visible {
    if (_filter.trim().isEmpty) return _rows;
    final q = _filter.toLowerCase();
    return _rows
        .where((r) =>
            '${r['action']}'.toLowerCase().contains(q) ||
            '${r['details']}'.toLowerCase().contains(q) ||
            '${r['operator']}'.toLowerCase().contains(q))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _visible;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.fact_check,
        title: 'Audit Ledger',
        pill: '${rows.length} entries',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.arrowsRotate,
            label: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      search: GlassSearchBar(
        hintText: 'Search audit entries...',
        onChanged: (v) => setState(() => _filter = v),
      ),
      child: rows.isEmpty
          ? const GlassEmptyState(
              icon: FontAwesomeIcons.clipboardCheck,
              title: 'No audit entries',
              subtitle: 'Actions taken in the app are recorded here',
            )
          : ListView.builder(
              itemCount: rows.length,
              itemBuilder: (_, i) {
                final r = rows[i];
                return GlassListCard(
                  icon: FontAwesomeIcons.clipboardCheck,
                  iconColor: GlassLiquidTheme.accentTeal,
                  title: '${r['action']} — ${r['details']}',
                  subtitle:
                      '${DateFormat('dd MMM yyyy HH:mm:ss').format(DateTime.parse(r['at'] as String))} · ${r['operator']}',
                );
              },
            ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../db/pos_database.dart';
import '../services/shortcuts.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';

class AuditScreen extends StatefulWidget {
  const AuditScreen({super.key});

  @override
  State<AuditScreen> createState() => _AuditScreenState();
}

class _AuditScreenState extends State<AuditScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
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
        .where(
          (r) =>
              '${r['action']}'.toLowerCase().contains(q) ||
              '${r['details']}'.toLowerCase().contains(q) ||
              '${r['operator']}'.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  List<PosAction> get _actions => [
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
  ];

  @override
  Widget build(BuildContext context) {
    return ScreenShortcuts(actions: _actions, child: _buildBody());
  }

  Widget _buildBody() {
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
        controller: _search,
        focusNode: _searchFocus,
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
                final action = '${r['action']}';
                final orange =
                    action.contains('override') ||
                    action.contains('markdown') ||
                    '${r['details']}'.toUpperCase().contains('ORANGE');
                return GlassListCard(
                  icon: orange
                      ? FontAwesomeIcons.triangleExclamation
                      : FontAwesomeIcons.clipboardCheck,
                  iconColor: orange
                      ? GlassLiquidTheme.accentOrange
                      : GlassLiquidTheme.accentTeal,
                  title: '${r['action']} — ${r['details']}',
                  subtitle:
                      '${DateFormat('dd MMM yyyy HH:mm:ss').format(DateTime.parse(r['at'] as String))} · ${r['operator']}',
                );
              },
            ),
    );
  }
}

import 'package:flutter/material.dart';

import 'package:control_core/control_core.dart';


import '../theme/leon_theme.dart';
import '../widgets/branch_selector.dart';
import '../widgets/control_states.dart';
import '../widgets/leon/leon_bezel_card.dart';
import '../widgets/leon/leon_brand_header.dart';

/// The manager's read-only view of the POS records, one chip per table. Rows
/// come straight from the portal; columns are whatever the portal returns.
class RecordsScreen extends StatefulWidget {
  const RecordsScreen({super.key});

  @override
  State<RecordsScreen> createState() => _RecordsScreenState();
}

class _RecordsScreenState extends State<RecordsScreen> {
  static const _sources = [
    ('Sales', '/api/control/sales'),
    ('Inventory', '/api/control/inventory'),
    ('Loans', '/api/control/loans'),
    ('Expenses', '/api/control/expenses'),
    ('Staff shifts', '/api/control/shifts'),
    ('Audit', '/api/control/audit'),
  ];

  int _sel = 0;
  List<Map<String, dynamic>>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _rows = null;
      _error = null;
    });
    try {
      final rows = await CloudApi.instance.list(_sources[_sel].$2);
      if (mounted) setState(() => _rows = rows);
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString().replaceAll('Exception: ', ''));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LeonBrandHeader(title: 'Records'),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: _sources.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final selected = i == _sel;
                return ChoiceChip(
                  label: Text(_sources[i].$1),
                  selected: selected,
                  onSelected: (_) {
                    setState(() => _sel = i);
                    _load();
                  },
                  showCheckmark: false,
                  labelStyle: LeonTypography.mono(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white : LeonColors.accent),
                  selectedColor: LeonColors.accent,
                );
              },
            ),
          ),
          const SizedBox(height: 8),
          BranchSelector(onChanged: _load),
          const SizedBox(height: 8),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_error != null) return ControlError(error: _error!, onRetry: _load);
    if (_rows == null) return const ControlLoading();
    if (_rows!.isEmpty) {
      return Center(
        child: Text('No records yet',
            style:
                LeonTypography.sans(color: LeonColors.muted, fontSize: 13)),
      );
    }
    final cols = _rows!.first.keys.toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 120),
        children: [
          LeonBezelCard(
            padding: const EdgeInsets.all(4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 40,
                dataRowMinHeight: 38,
                dataRowMaxHeight: 46,
                columnSpacing: 22,
                columns: [
                  for (final c in cols)
                    DataColumn(
                        label: Text(c,
                            style: LeonTypography.sectionLabel())),
                ],
                rows: [
                  for (final r in _rows!)
                    DataRow(cells: [
                      for (final c in cols)
                        DataCell(Text('${r[c] ?? ''}',
                            style: LeonTypography.sans(fontSize: 12))),
                    ]),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

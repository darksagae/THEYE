import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/produce_config.dart';
import '../db/produce_database.dart';
import '../models/models.dart';
import 'poe_sheet_screen.dart';

/// Point of Entry — where a seller's bags are first weighed in, one sheet
/// per delivery. Open sheets carry on where they stopped; registered ones
/// open read-only.
class PoeTab extends StatefulWidget {
  const PoeTab({super.key});

  @override
  State<PoeTab> createState() => _PoeTabState();
}

class _PoeTabState extends State<PoeTab> {
  final _money = NumberFormat('#,##0');
  List<Map<String, dynamic>> _sheets = [];

  Future<void> _load() async {
    final d = await ProduceDatabase.instance.db;
    final rows = await d.rawQuery('''
      SELECT s.*,
             COALESCE(SUM(b.kg), 0) AS total_kg,
             COUNT(CASE WHEN b.kg > 0 THEN 1 END) AS bags
        FROM poe_sheets s
        LEFT JOIN poe_bags b ON b.sheet_id = s.id
       GROUP BY s.id
       ORDER BY (s.status = 'open') DESC, s.started_at DESC
       LIMIT 200''');
    if (!mounted) return;
    setState(() => _sheets = rows);
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _open(int id, {bool readOnly = false}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => PoeSheetScreen(sheetId: id, readOnly: readOnly)),
    );
    _load();
  }

  Future<void> _newSheet() async {
    final p = ProduceConfig.instance.profile;
    final name = TextEditingController();
    final price = TextEditingController();
    final labour = TextEditingController(
        text: p.poeLaborPerBag.toStringAsFixed(0));
    String? nameError;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => GlassDialog(
          icon: FontAwesomeIcons.clipboardList,
          title: 'New POE sheet',
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            GlassField(
              controller: name,
              label: 'Name on the sheet',
              hint: 'e.g. JUDE YELLOW',
              helper: 'The seller, and the produce if it helps tell sheets apart',
              autofocus: true,
              errorText: nameError,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) {
                if (nameError != null) setD(() => nameError = null);
              },
            ),
            GlassField(
              controller: price,
              label: 'Price per kg (${p.currency})',
              hint: 'e.g. 2900',
              helper: 'Can be filled in on the sheet later',
              keyboardType: TextInputType.number,
            ),
            GlassField(
              controller: labour,
              label: 'Labor per bag (${p.currency})',
              helper: 'Deducted from the seller: Net = Total cash − Labor',
              keyboardType: TextInputType.number,
            ),
          ]),
          actions: [
            GlassDialogButton(
                label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
            GlassDialogButton(
              primary: true,
              label: 'Start sheet',
              icon: FontAwesomeIcons.scaleBalanced,
              onPressed: () async {
                final n = name.text.trim();
                if (n.isEmpty) {
                  setD(() => nameError = 'A name is required');
                  return;
                }
                double parse(String s) =>
                    double.tryParse(s.trim().replaceAll(',', '')) ?? 0;
                final labourRate = parse(labour.text);
                // The rate the yard last used is the one the next sheet
                // should offer.
                if (labourRate != p.poeLaborPerBag) {
                  p.poeLaborPerBag = labourRate;
                  await ProduceConfig.instance.save();
                }
                final d = await ProduceDatabase.instance.db;
                final id = await d.insert('poe_sheets', {
                  'name': n.toUpperCase(),
                  'price_per_kg': parse(price.text),
                  'labor_per_bag': labourRate,
                  'operator': Session.instance.username,
                  'started_at': DateTime.now().toIso8601String(),
                });
                await ProduceDatabase.instance
                    .audit(Session.instance.username, 'poe_open', n);
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) await _open(id);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final open = _sheets.where((s) => s['status'] == 'open').length;
    final currency = ProduceConfig.instance.profile.currency;
    return GlassScreen(
      header: GlassHeader(
        icon: FontAwesomeIcons.clipboardList,
        title: 'POE — point of entry',
        pill: '$open open',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.plus,
            label: 'New sheet',
            onPressed: _newSheet,
          ),
        ],
      ),
      child: _sheets.isEmpty
          ? const GlassEmptyState(
              icon: FontAwesomeIcons.clipboardList,
              title: 'No POE sheets yet',
              subtitle: 'Start a sheet for each seller as their bags come in',
            )
          : ListView.builder(
              itemCount: _sheets.length,
              itemBuilder: (_, i) {
                final s = _sheets[i];
                final isOpen = s['status'] == 'open';
                final kg = (s['total_kg'] as num).toDouble();
                final bags = s['bags'] as int;
                final net = kg * (s['price_per_kg'] as num).toDouble() -
                    bags * (s['labor_per_bag'] as num).toDouble();
                return GlassListCard(
                  icon: FontAwesomeIcons.clipboardList,
                  iconColor: isOpen
                      ? GlassLiquidTheme.accentBlue
                      : GlassLiquidTheme.accentGreen,
                  title: s['name'] as String,
                  subtitle: '${_money.format(kg)} kg · $bags bags · '
                      'Net $currency ${_money.format(net)} · '
                      '${DateFormat('dd MMM HH:mm').format(DateTime.parse(s['started_at'] as String))}'
                      ' · ${s['operator']}',
                  chips: [
                    GlassChip(
                      label: isOpen ? 'OPEN' : 'REGISTERED',
                      color: isOpen
                          ? GlassLiquidTheme.accentBlue
                          : GlassLiquidTheme.accentGreen,
                    ),
                  ],
                  trailing: Icon(
                      isOpen ? Icons.chevron_right : Icons.visibility),
                  onTap: () => _open(s['id'] as int, readOnly: !isOpen),
                );
              },
            ),
    );
  }
}

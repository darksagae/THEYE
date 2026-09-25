import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/produce_config.dart';
import '../db/produce_database.dart';
import '../models/models.dart';
import 'day_picker.dart';
import 'poe_sheet_screen.dart';
import 'truck_entry_screen.dart';

/// Offloading and Onloading share this tab — the same weighing workflow in
/// opposite directions. A day at a time: POE sheets filed to this side and
/// trucks registered on the chosen date, with any truck still being weighed
/// kept at the top whatever day it was started.
class TrucksTab extends StatefulWidget {
  final String kind; // 'offloading' | 'onloading'
  const TrucksTab({super.key, required this.kind});

  @override
  State<TrucksTab> createState() => _TrucksTabState();
}

class _TrucksTabState extends State<TrucksTab> {
  final _money = NumberFormat('#,##0');
  DateTime _day = dayOf(DateTime.now());
  List<Map<String, dynamic>> _open = [];

  /// Everything filed here on [_day]: POE sheets saved to this side, and
  /// trucks registered on it. Newest first.
  List<({bool poe, String at, Map<String, dynamic> row})> _records = [];

  Future<void> _load() async {
    final d = await ProduceDatabase.instance.db;
    final key = dayKey(_day);
    final open = await d.query('trucks',
        where: "kind = ? AND status = 'open'",
        whereArgs: [widget.kind],
        orderBy: 'started_at DESC');
    final trucks = await d.rawQuery('''
      SELECT t.*, COALESCE(SUM(b.kg), 0) AS total_kg, COUNT(b.id) AS bags
        FROM trucks t
        LEFT JOIN bag_weights b ON b.truck_id = t.id
       WHERE t.kind = ? AND t.status = 'registered'
         AND substr(COALESCE(t.registered_at, t.started_at), 1, 10) = ?
       GROUP BY t.id''', [widget.kind, key]);
    final sheets = await d.rawQuery('''
      SELECT s.*, COALESCE(SUM(b.kg), 0) AS total_kg,
             COUNT(CASE WHEN b.kg > 0 THEN 1 END) AS bags
        FROM poe_sheets s
        LEFT JOIN poe_bags b ON b.sheet_id = s.id
       WHERE s.filed_as = ? AND substr(s.registered_at, 1, 10) = ?
       GROUP BY s.id''', [widget.kind, key]);
    final records = [
      for (final t in trucks)
        (
          poe: false,
          at: (t['registered_at'] ?? t['started_at']) as String,
          row: t,
        ),
      for (final s in sheets)
        (poe: true, at: s['registered_at'] as String, row: s),
    ]..sort((a, b) => b.at.compareTo(a.at));
    if (!mounted) return;
    setState(() {
      _open = open;
      _records = records;
    });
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
    // Blank required fields used to make the button do nothing at all, with
    // no message — it read as "start weighing is broken". Now each field says
    // what is missing.
    String? plateError, sellerError, buyerError;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => GlassDialog(
          icon: FontAwesomeIcons.truck,
          title: 'New ${widget.kind} truck',
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            GlassField(
              controller: plate,
              label: 'Truck plate',
              autofocus: true,
              errorText: plateError,
              textCapitalization: TextCapitalization.characters,
              onChanged: (_) {
                if (plateError != null) setD(() => plateError = null);
              },
            ),
            GlassField(
              controller: seller,
              label: 'Seller (farmer)',
              errorText: sellerError,
              onChanged: (_) {
                if (sellerError != null) setD(() => sellerError = null);
              },
            ),
            GlassField(
              controller: buyer,
              label: 'Buyer',
              errorText: buyerError,
              onChanged: (_) {
                if (buyerError != null) setD(() => buyerError = null);
              },
            ),
            GlassField(
              controller: commodity,
              label: 'Commodity',
              hint: 'e.g. maize, beans',
              helper: 'Optional',
            ),
          ]),
          actions: [
            GlassDialogButton(
                label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
            GlassDialogButton(
              primary: true,
              label: 'Start weighing',
              icon: FontAwesomeIcons.scaleBalanced,
              onPressed: () async {
                setD(() {
                  plateError =
                      plate.text.trim().isEmpty ? 'Truck plate is required' : null;
                  sellerError =
                      seller.text.trim().isEmpty ? 'Seller is required' : null;
                  buyerError =
                      buyer.text.trim().isEmpty ? 'Buyer is required' : null;
                });
                if (plateError != null ||
                    sellerError != null ||
                    buyerError != null) {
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
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final offloading = widget.kind == 'offloading';
    final colour =
        offloading ? GlassLiquidTheme.accentGreen : GlassLiquidTheme.accentOrange;
    final currency = ProduceConfig.instance.profile.currency;
    final kg = _records.fold<num>(0, (a, r) => a + (r.row['total_kg'] as num));
    final poeNet = _records
        .where((r) => r.poe)
        .fold<double>(0, (a, r) => a + poeRowNet(r.row));
    final dayLabel = DateFormat('EEE d MMM').format(_day);

    Widget sectionTitle(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Text(text,
              style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: GlassLiquidTheme.textSecondary)),
        );

    Future<void> openTruck(Map<String, dynamic> t) async {
      await Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => TruckEntryScreen(
                  truckId: t['id'] as int,
                  readOnly: t['status'] == 'registered')));
      _load();
    }

    return GlassScreen(
      header: GlassHeader(
        icon: offloading ? Icons.download : Icons.upload,
        title: offloading
            ? 'Offloading — goods coming in'
            : 'Onloading — goods going out',
        pill: '${_records.length} on $dayLabel',
        actions: [
          DayPicker(
            day: _day,
            onChanged: (d) {
              setState(() => _day = d);
              _load();
            },
          ),
          GlassActionButton(
            icon: FontAwesomeIcons.truck,
            label: 'New truck',
            onPressed: _newTruck,
          ),
        ],
      ),
      child: ListView(children: [
        if (_open.isNotEmpty) ...[
          sectionTitle('Still open'),
          for (final t in _open)
            GlassListCard(
              icon: FontAwesomeIcons.truck,
              iconColor: colour,
              title: '${t['truck_plate']} · ${t['seller']} → ${t['buyer']}',
              subtitle:
                  '${t['commodity']} · started ${DateFormat('dd MMM HH:mm').format(DateTime.parse(t['started_at'] as String))} · ${t['operator']}',
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openTruck(t),
            ),
        ],
        sectionTitle(_records.isEmpty
            ? 'Nothing recorded on $dayLabel'
            : 'Recorded on $dayLabel · ${_records.length} · '
                '${_money.format(kg)} kg'
                '${poeNet != 0 ? ' · POE net $currency ${_money.format(poeNet)}' : ''}'),
        for (final r in _records)
          r.poe
              ? GlassListCard(
                  icon: FontAwesomeIcons.clipboardList,
                  iconColor: colour,
                  title: r.row['name'] as String,
                  chips: [GlassChip(label: 'POE', color: colour)],
                  subtitle:
                      '${_money.format(r.row['total_kg'])} kg · ${r.row['bags']} bags · '
                      'Net $currency ${_money.format(poeRowNet(r.row))}'
                      '${Session.instance.seesLoans && ((r.row['loan_settled'] as num?) ?? 0) > 0 ? ' · settled ${_money.format(r.row['loan_settled'])} of ${r.row['trader']}\'s loan' : ''}'
                      ' · ${DateFormat('HH:mm').format(DateTime.parse(r.at))} · ${r.row['operator']}',
                  trailing: const Icon(Icons.visibility),
                  onTap: () async {
                    await Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                PoeSheetScreen(sheetId: r.row['id'] as int)));
                    _load();
                  },
                )
              : GlassListCard(
                  icon: FontAwesomeIcons.truck,
                  iconColor: colour,
                  title:
                      '${r.row['truck_plate']} · ${r.row['seller']} → ${r.row['buyer']}',
                  chips: [GlassChip(label: 'TRUCK', color: colour)],
                  subtitle:
                      '${r.row['commodity']} · ${r.row['bags']} bags · '
                      '${_money.format(r.row['total_kg'])} kg · '
                      '${DateFormat('HH:mm').format(DateTime.parse(r.at))} · ${r.row['operator']}',
                  trailing: const Icon(Icons.visibility),
                  onTap: () => openTruck(r.row),
                ),
      ]),
    );
  }
}

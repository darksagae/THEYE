import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../db/produce_database.dart';
import '../models/models.dart';
import '../theme/glass_liquid_theme.dart';
import '../widgets/glass_ui.dart';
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
    return GlassScreen(
      header: GlassHeader(
        icon: offloading ? Icons.download : Icons.upload,
        title: offloading
            ? 'Offloading — goods coming in'
            : 'Onloading — goods going out',
        pill: '${_open.length} open',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.truck,
            label: 'New truck',
            onPressed: _newTruck,
          ),
        ],
      ),
      child: _open.isEmpty
          ? const GlassEmptyState(
              icon: FontAwesomeIcons.truck,
              title: 'No open trucks',
              subtitle: 'Start a truck to begin weighing',
            )
          : ListView.builder(
              itemCount: _open.length,
              itemBuilder: (_, i) {
                final t = _open[i];
                return GlassListCard(
                  icon: FontAwesomeIcons.truck,
                  iconColor: offloading
                      ? GlassLiquidTheme.accentGreen
                      : GlassLiquidTheme.accentOrange,
                  title:
                      '${t['truck_plate']} · ${t['seller']} → ${t['buyer']}',
                  subtitle:
                      '${t['commodity']} · started ${DateFormat('dd MMM HH:mm').format(DateTime.parse(t['started_at'] as String))} · ${t['operator']}',
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    await Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                TruckEntryScreen(truckId: t['id'] as int)));
                    _load();
                  },
                );
              },
            ),
    );
  }
}

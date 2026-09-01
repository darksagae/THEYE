import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/produce_config.dart';
import '../db/produce_database.dart';
import '../models/models.dart';
import '../services/truck_sheet_service.dart';
import 'package:theye_ui/theme.dart';

/// One truck's weighing table. Weights are typed exactly as read off the
/// scale; the screen groups them into blocks of 5 lines with a balance under
/// each block — the same way the paper books are kept.
class TruckEntryScreen extends StatefulWidget {
  final int truckId;
  final bool readOnly;
  const TruckEntryScreen(
      {super.key, required this.truckId, this.readOnly = false});

  @override
  State<TruckEntryScreen> createState() => _TruckEntryScreenState();
}

class _TruckEntryScreenState extends State<TruckEntryScreen> {
  final _money = NumberFormat('#,##0');
  final _weight = TextEditingController();
  final _weightFocus = FocusNode();
  final _price = TextEditingController();
  Map<String, dynamic>? _truck;
  List<double> _weights = [];

  Future<void> _load() async {
    final d = await ProduceDatabase.instance.db;
    final t = await d
        .query('trucks', where: 'id = ?', whereArgs: [widget.truckId]);
    final rows = await d.query('bag_weights',
        where: 'truck_id = ?',
        whereArgs: [widget.truckId],
        orderBy: 'position');
    setState(() {
      _truck = t.first;
      _weights =
          rows.map((r) => (r['kg'] as num).toDouble()).toList();
      final price = (_truck!['buying_price_per_kg'] as num).toDouble();
      if (price > 0 && _price.text.isEmpty) {
        _price.text = price.toString();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _addWeight(String text) async {
    final kg = double.tryParse(text.replaceAll(',', ''));
    if (kg == null || kg <= 0) return;
    final d = await ProduceDatabase.instance.db;
    await d.insert('bag_weights', {
      'truck_id': widget.truckId,
      'position': _weights.length,
      'kg': kg,
    });
    _weight.clear();
    _weightFocus.requestFocus();
    await _load();
  }

  Future<void> _removeLast() async {
    if (_weights.isEmpty) return;
    final d = await ProduceDatabase.instance.db;
    await d.delete('bag_weights',
        where:
            'truck_id = ? AND position = (SELECT MAX(position) FROM bag_weights WHERE truck_id = ?)',
        whereArgs: [widget.truckId, widget.truckId]);
    await _load();
  }

  Future<void> _savePrice() async {
    final price = double.tryParse(_price.text.replaceAll(',', '')) ?? 0;
    final d = await ProduceDatabase.instance.db;
    await d.update('trucks', {'buying_price_per_kg': price},
        where: 'id = ?', whereArgs: [widget.truckId]);
    await _load();
  }

  Future<void> _register() async {
    if (_weights.isEmpty) {
      _toast('Record at least one bag before registering');
      return;
    }
    await _savePrice();
    final d = await ProduceDatabase.instance.db;
    await d.update(
        'trucks',
        {
          'status': 'registered',
          'registered_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [widget.truckId]);
    await ProduceDatabase.instance.audit(Session.instance.username,
        'truck_registered', '${_truck!['truck_plate']} ${_weights.length} bags');
    if (!mounted) return;
    _toast('Truck registered and saved');
    Navigator.pop(context, true);
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, child) {
        return Scaffold(
          body: Container(
            decoration:
                BoxDecoration(gradient: themeProvider.backgroundGradient),
            child: SafeArea(child: _buildBody()),
          ),
        );
      },
    );
  }

  Widget _buildBody() {
    if (_truck == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final t = _truck!;
    final price = double.tryParse(_price.text.replaceAll(',', '')) ?? 0;
    final totals = TruckTotals(_weights, price);
    final p = ProduceConfig.instance.profile;
    final registered = t['status'] == 'registered' || widget.readOnly;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.local_shipping,
        title:
            '${(t['kind'] as String).toUpperCase()} · ${t['truck_plate']} · ${t['seller']} → ${t['buyer']}',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.arrowLeft,
            label: 'Back',
            onPressed: () => Navigator.pop(context),
          ),
          GlassActionButton(
            icon: FontAwesomeIcons.print,
            label: 'Print sheet',
            onPressed: () async {
              final bytes =
                  await TruckSheetService.build(truck: t, totals: totals);
              await TruckSheetService.print(bytes);
            },
          ),
          if (!registered)
            GlassActionButton(
              icon: FontAwesomeIcons.check,
              label: 'Register truck',
              onPressed: _register,
            ),
        ],
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Entry panel
        SizedBox(
          width: 320,
          child: GlassPanel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!registered) ...[
                    TextField(
                      controller: _weight,
                      focusNode: _weightFocus,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      style: GoogleFonts.poppins(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: GlassLiquidTheme.textPrimary),
                      textAlign: TextAlign.center,
                      onSubmitted: _addWeight,
                      decoration:
                          _fieldDecoration('Bag weight (kg) — press Enter'),
                    ),
                    const SizedBox(height: 12),
                    GlassActionButton(
                      icon: FontAwesomeIcons.rotateLeft,
                      label: 'Remove last entry',
                      onPressed: _removeLast,
                    ),
                    Divider(height: 28, color: Colors.white.withOpacity(0.15)),
                  ],
                  TextField(
                    controller: _price,
                    enabled: !registered,
                    keyboardType: TextInputType.number,
                    style: GoogleFonts.poppins(color: GlassLiquidTheme.textPrimary),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _savePrice(),
                    decoration: _fieldDecoration(
                        'Buying price per kg (${p.currency})'),
                  ),
                  const SizedBox(height: 16),
                  _sum('Bags', '${totals.bags}'),
                  _sum('Total weight', '${_money.format(totals.totalKg)} kg'),
                  _sum('Payable to seller',
                      '${p.currency} ${_money.format(totals.farmerAmount)}',
                      highlight: true),
                  _sum('Workers pay',
                      '${p.currency} ${_money.format(totals.workersPay)}',
                      highlight: true),
                  const SizedBox(height: 6),
                  Text(
                    'Pay rule: bags below ${_money.format(p.bagThresholdKg)} kg '
                    '= ${_money.format(p.payBelowThreshold)} each · '
                    '${_money.format(p.bagThresholdKg)} kg and above '
                    '= ${_money.format(p.payAtOrAboveThreshold)} each',
                    style: GoogleFonts.poppins(
                        fontSize: 11, color: Colors.white.withOpacity(0.5)),
                  ),
                ]),
          ),
        ),
        const SizedBox(width: 16),
        // The paper-book table: blocks of 5 with balances
        Expanded(
          child: _weights.isEmpty
              ? const GlassEmptyState(
                  icon: FontAwesomeIcons.scaleBalanced,
                  title: 'No bags weighed yet',
                  subtitle:
                      'Type the first bag weight and press Enter — entries appear '
                      'in blocks of 5 with a balance under each',
                )
              : SingleChildScrollView(
                  child: Wrap(spacing: 12, runSpacing: 12, children: [
                    for (var b = 0; b < totals.blocks.length; b++)
                      Container(
                        width: 110,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.08),
                          border: Border.all(
                              color: Colors.white.withOpacity(0.25)),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(children: [
                          for (final w in totals.blocks[b])
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                  border: Border(
                                      bottom: BorderSide(
                                          color: Colors.white
                                              .withOpacity(0.12)))),
                              child: Text(_money.format(w),
                                  textAlign: TextAlign.right,
                                  style: GoogleFonts.poppins(
                                      fontSize: 13, color: GlassLiquidTheme.textPrimary)),
                            ),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            color: Colors.white.withOpacity(0.08),
                            child: Text(
                                '= ${_money.format(totals.blocks[b].fold(0.0, (a, w) => a + w))}',
                                textAlign: TextAlign.right,
                                style: GoogleFonts.poppins(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: GlassLiquidTheme.accentGreen)),
                          ),
                        ]),
                      ),
                  ]),
                ),
        ),
      ]),
    );
  }

  InputDecoration _fieldDecoration(String label) => InputDecoration(
        labelText: label,
        labelStyle: GoogleFonts.poppins(color: GlassLiquidTheme.textSecondary, fontSize: 13),
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Colors.white.withOpacity(0.25)),
          borderRadius: BorderRadius.circular(12),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: BorderSide(color: GlassLiquidTheme.accentBlue),
          borderRadius: BorderRadius.circular(12),
        ),
        disabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
          borderRadius: BorderRadius.circular(12),
        ),
      );

  Widget _sum(String k, String v, {bool highlight = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(k,
                  style: GoogleFonts.poppins(
                      fontSize: 13, color: GlassLiquidTheme.textSecondary)),
              Text(v,
                  style: GoogleFonts.poppins(
                      fontWeight: FontWeight.bold,
                      fontSize: highlight ? 16 : 14,
                      color: highlight
                          ? GlassLiquidTheme.accentGreen
                          : GlassLiquidTheme.textPrimary)),
            ]),
      );
}

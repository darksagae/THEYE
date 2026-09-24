import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/produce_config.dart';
import '../db/ledgers.dart';
import '../db/produce_database.dart';
import '../models/models.dart';
import 'poe_sheet_screen.dart';

/// Point of Entry — the sheet a client's bags are weighed onto as they come
/// in. Record until the goods are done, save, and the next client gets a
/// clean sheet. Sheets saved as Pending wait on the right until filed.
class PoeTab extends StatefulWidget {
  const PoeTab({super.key});

  @override
  State<PoeTab> createState() => _PoeTabState();
}

class _PoeTabState extends State<PoeTab> {
  final _money = NumberFormat('#,##0');
  int? _active;
  List<Map<String, dynamic>> _pending = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await ProduceDatabase.instance.db;
    final active = await Ledgers.activeSheet(d,
        operator: Session.instance.username,
        laborPerBag: ProduceConfig.instance.profile.poeLaborPerBag);
    // Saved before sheets were filed at all counts as pending too: nobody
    // has said where those goods went.
    final pending = await d.rawQuery('''
      SELECT s.*, COALESCE(SUM(b.kg), 0) AS total_kg,
             COUNT(CASE WHEN b.kg > 0 THEN 1 END) AS bags
        FROM poe_sheets s
        LEFT JOIN poe_bags b ON b.sheet_id = s.id
       WHERE s.status = 'registered'
         AND (s.filed_as IS NULL OR s.filed_as = 'pending')
       GROUP BY s.id
       ORDER BY s.registered_at DESC''');
    if (!mounted) return;
    setState(() {
      _active = active;
      _pending = pending;
    });
  }

  @override
  Widget build(BuildContext context) {
    return GlassScreen(
      header: GlassHeader(
        icon: FontAwesomeIcons.clipboardList,
        title: 'POE — point of entry',
        pill: '${_pending.length} pending',
      ),
      child: _active == null
          ? const Center(child: CircularProgressIndicator())
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: PoeSheetEditor(
                  // A new key per sheet: saving hands the next client a
                  // fresh editor rather than the last one's leftovers.
                  key: ValueKey(_active),
                  sheetId: _active!,
                  onSaved: _load,
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(width: 290, child: _pendingPanel()),
            ]),
    );
  }

  Widget _pendingPanel() {
    final currency = ProduceConfig.instance.profile.currency;
    return GlassPanel(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Pending',
            style: GoogleFonts.poppins(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: GlassLiquidTheme.textPrimary)),
        Text('Saved, not yet filed to Offloading or Onloading',
            style: GoogleFonts.poppins(
                fontSize: 11, color: GlassLiquidTheme.textTertiary)),
        const SizedBox(height: 10),
        if (_pending.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text('Nothing pending',
                style: GoogleFonts.poppins(
                    fontSize: 13, color: GlassLiquidTheme.textSecondary)),
          ),
        for (final s in _pending)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => PoeSheetScreen(sheetId: s['id'] as int)),
              );
              _load();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              child: Row(children: [
                FaIcon(FontAwesomeIcons.hourglassHalf,
                    size: 14, color: GlassLiquidTheme.accentOrange),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s['name'] as String,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.poppins(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: GlassLiquidTheme.textPrimary)),
                        Text(
                          '${_money.format(s['total_kg'])} kg · ${s['bags']} bags · '
                          '$currency ${_money.format(poeRowNet(s))}',
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                              fontSize: 11,
                              color: GlassLiquidTheme.textSecondary),
                        ),
                      ]),
                ),
                Icon(Icons.chevron_right,
                    size: 18, color: GlassLiquidTheme.textTertiary),
              ]),
            ),
          ),
      ]),
    );
  }
}

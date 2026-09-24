import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/produce_config.dart';
import '../db/produce_database.dart';
import '../models/models.dart';

/// One Point of Entry sheet, laid out as the yard keeps it in Excel: the
/// seller's name over columns of five bag weights, the column total
/// underlined beneath each, then Total, Price, Bags, Labor, Total cash, Net.
///
/// Typing works the way it does in the spreadsheet — a weight and Enter moves
/// down the column, and from the bottom of one column to the top of the next.
class PoeSheetScreen extends StatefulWidget {
  final int sheetId;
  final bool readOnly;
  const PoeSheetScreen({super.key, required this.sheetId, this.readOnly = false});

  @override
  State<PoeSheetScreen> createState() => _PoeSheetScreenState();
}

class _PoeSheetScreenState extends State<PoeSheetScreen> {
  /// Columns per band. The yard's sheet has six; a seventh column starts a
  /// second band of six underneath rather than running off the screen.
  static const _band = 6;
  static const _cellWidth = 118.0;
  static const _cellHeight = 40.0;

  final _money = NumberFormat('#,##0');
  final _price = TextEditingController();
  final List<TextEditingController> _cellText = [];
  final List<FocusNode> _cellFocus = [];

  Map<String, dynamic>? _sheet;
  List<double> _cells = [];
  int? _focused;

  bool get _locked => widget.readOnly || _sheet?['status'] == 'registered';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    // Back mid-entry must not lose the weight being typed. Neither the focus
    // listener nor hasFocus can catch it — the cell's field has already
    // detached its node — but _focused still names the cell, and _saveCell
    // reads the text before its first await.
    if (_focused != null) _saveCell(_focused!);
    _price.dispose();
    for (final c in _cellText) {
      c.dispose();
    }
    for (final f in _cellFocus) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final d = await ProduceDatabase.instance.db;
    final s = await d.query('poe_sheets',
        where: 'id = ?', whereArgs: [widget.sheetId]);
    final rows = await d.query('poe_bags',
        where: 'sheet_id = ?', whereArgs: [widget.sheetId]);
    final size = rows.fold<int>(
        0, (m, r) => max(m, (r['position'] as int) + 1));
    final cells = List<double>.filled(size, 0);
    for (final r in rows) {
      cells[r['position'] as int] = (r['kg'] as num).toDouble();
    }
    if (!mounted) return;
    setState(() {
      _sheet = s.first;
      _cells = cells;
      final price = (_sheet!['price_per_kg'] as num).toDouble();
      if (_price.text.isEmpty && price > 0) _price.text = _fmt(price);
    });
    _syncCellFields();
  }

  /// How many columns to draw: at least the yard's six, and always one empty
  /// column past the last one in use so there is somewhere to keep typing.
  int get _columns {
    final lastUsed = _cells.lastIndexWhere((w) => w > 0);
    final used = lastUsed < 0 ? 0 : lastUsed ~/ PoeTotals.perColumn + 1;
    final wanted = _locked ? max(used, 1) : used + 1;
    return max(_band, (wanted / _band).ceil() * _band);
  }

  int get _cellCount => _columns * PoeTotals.perColumn;

  void _syncCellFields() {
    while (_cellText.length < _cellCount) {
      final i = _cellText.length;
      _cellText.add(TextEditingController());
      final f = FocusNode(debugLabel: 'POE cell $i');
      f.addListener(() {
        if (!mounted) return;
        if (!f.hasFocus) _saveCell(i);
        setState(() => _focused = f.hasFocus ? i : (_focused == i ? null : _focused));
      });
      _cellFocus.add(f);
    }
    for (var i = 0; i < _cellText.length; i++) {
      if (_cellFocus[i].hasFocus) continue;
      final w = i < _cells.length ? _cells[i] : 0.0;
      _cellText[i].text = w > 0 ? _fmt(w) : '';
    }
  }

  String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  double _parse(String text) =>
      double.tryParse(text.trim().replaceAll(',', '')) ?? 0;

  Future<void> _saveCell(int i) async {
    if (_locked) return;
    final kg = max(0.0, _parse(_cellText[i].text));
    final current = i < _cells.length ? _cells[i] : 0.0;
    if (kg == current) return;
    final d = await ProduceDatabase.instance.db;
    // Upsert, never delete: an emptied cell is stored as 0 (see _createPoe).
    await d.rawInsert(
      'INSERT INTO poe_bags(sheet_id, position, kg) VALUES(?, ?, ?) '
      'ON CONFLICT(sheet_id, position) DO UPDATE SET kg = excluded.kg',
      [widget.sheetId, i, kg],
    );
    if (!mounted) return;
    setState(() {
      if (_cells.length <= i) {
        _cells = [..._cells, ...List.filled(i + 1 - _cells.length, 0.0)];
      }
      _cells[i] = kg;
    });
    _syncCellFields();
  }

  Future<void> _submitCell(int i) async {
    await _saveCell(i);
    if (!mounted) return;
    final next = i + 1;
    if (next >= _cellFocus.length) {
      setState(_syncCellFields);
    }
    if (next < _cellFocus.length) _cellFocus[next].requestFocus();
  }

  Future<void> _savePrice() async {
    final d = await ProduceDatabase.instance.db;
    await d.update('poe_sheets', {'price_per_kg': _parse(_price.text)},
        where: 'id = ?', whereArgs: [widget.sheetId]);
    await _load();
  }

  Future<void> _register() async {
    for (var i = 0; i < _cellFocus.length; i++) {
      if (_cellFocus[i].hasFocus) await _saveCell(i);
    }
    final totals = _totals;
    if (totals.bags == 0) {
      _toast('Enter at least one bag weight before registering');
      return;
    }
    if (_parse(_price.text) <= 0) {
      _toast('Enter the price per kg before registering');
      return;
    }
    await _savePrice();
    final d = await ProduceDatabase.instance.db;
    await d.update(
      'poe_sheets',
      {
        'status': 'registered',
        'registered_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [widget.sheetId],
    );
    await ProduceDatabase.instance.audit(
      Session.instance.username,
      'poe_registered',
      '${_sheet!['name']} ${totals.bags} bags, net ${_money.format(totals.net)}',
    );
    if (!mounted) return;
    _toast('Sheet registered and saved');
    Navigator.pop(context, true);
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  PoeTotals get _totals => PoeTotals(
        _cells,
        pricePerKg: _parse(_price.text),
        laborPerBag: (_sheet!['labor_per_bag'] as num).toDouble(),
      );

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) => Scaffold(
        body: Container(
          decoration: BoxDecoration(gradient: themeProvider.backgroundGradient),
          child: SafeArea(child: _buildBody()),
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_sheet == null) return const Center(child: CircularProgressIndicator());
    final s = _sheet!;
    return GlassScreen(
      header: GlassHeader(
        icon: FontAwesomeIcons.clipboardList,
        title: 'POE · ${s['name']}',
        pill: _locked ? 'Registered' : 'Open',
        actions: [
          GlassActionButton(
            icon: FontAwesomeIcons.arrowLeft,
            label: 'Back',
            onPressed: () => Navigator.pop(context),
          ),
          if (!_locked)
            GlassActionButton(
              icon: FontAwesomeIcons.check,
              label: 'Register sheet',
              onPressed: _register,
            ),
        ],
      ),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          GlassPanel(child: _buildGrid(s['name'] as String)),
          const SizedBox(height: 16),
          GlassPanel(child: _buildSummary()),
        ]),
      ),
    );
  }

  Widget _buildGrid(String name) {
    final totals = _totals;
    final columnTotals = totals.columnTotals(_columns);
    final bands = _columns ~/ _band;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: FocusTraversalGroup(
        // Down the column first, like Enter in the spreadsheet — the default
        // reading-order policy would Tab across the row instead.
        policy: OrderedTraversalPolicy(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: _cellWidth * _band,
            child: Text(
              name.toUpperCase(),
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.5,
                color: GlassLiquidTheme.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          for (var b = 0; b < bands; b++) ...[
            if (b > 0) const SizedBox(height: 18),
            Container(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: GlassLiquidTheme.borderStandard),
                  left: BorderSide(color: GlassLiquidTheme.borderStandard),
                ),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (var c = b * _band; c < (b + 1) * _band; c++)
                  Column(children: [
                    for (var r = 0; r < PoeTotals.perColumn; r++)
                      _cell(c * PoeTotals.perColumn + r),
                    _columnTotal(columnTotals[c]),
                  ]),
              ]),
            ),
          ],
        ]),
      ),
    );
  }

  BoxDecoration _gridLines({bool selected = false}) => BoxDecoration(
        color: selected
            ? GlassLiquidTheme.accentGreen.withOpacity(0.08)
            : Colors.transparent,
        border: selected
            ? Border.all(color: GlassLiquidTheme.accentGreen, width: 2)
            : Border(
                right: BorderSide(color: GlassLiquidTheme.borderStandard),
                bottom: BorderSide(color: GlassLiquidTheme.borderStandard),
              ),
      );

  Widget _cell(int i) {
    final value = i < _cells.length ? _cells[i] : 0.0;
    final style = GoogleFonts.poppins(
      fontSize: 15,
      color: GlassLiquidTheme.textPrimary,
    );
    return Container(
      width: _cellWidth,
      height: _cellHeight,
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: _gridLines(selected: _focused == i),
      child: _locked
          ? Text(value > 0 ? _fmt(value) : '', style: style)
          : FocusTraversalOrder(
              order: NumericFocusOrder(i.toDouble()),
              child: TextField(
                controller: _cellText[i],
                focusNode: _cellFocus[i],
                autofocus: i == _cells.lastIndexWhere((w) => w > 0) + 1 &&
                    _focused == null,
                textAlign: TextAlign.right,
                style: style,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                cursorColor: GlassLiquidTheme.accentGreen,
                decoration: const InputDecoration.collapsed(hintText: ''),
                onSubmitted: (_) => _submitCell(i),
              ),
            ),
    );
  }

  /// The column total, underlined the way the sheet underlines it.
  Widget _columnTotal(double sum) => Container(
        width: _cellWidth,
        height: _cellHeight,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: _gridLines(),
        child: Text(
          _money.format(sum),
          style: GoogleFonts.poppins(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: GlassLiquidTheme.textPrimary,
            decoration: TextDecoration.underline,
          ),
        ),
      );

  Widget _buildSummary() {
    final t = _totals;
    final p = ProduceConfig.instance.profile;
    final labourRate = (_sheet!['labor_per_bag'] as num).toDouble();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: 460,
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: GlassLiquidTheme.borderStandard),
            left: BorderSide(color: GlassLiquidTheme.borderStandard),
          ),
        ),
        child: Column(children: [
          _summaryRow('Total', Text(_money.format(t.total), style: _value())),
          _summaryRow(
            'Price',
            _locked
                ? Text(_money.format(t.pricePerKg), style: _value())
                : TextField(
                    controller: _price,
                    textAlign: TextAlign.right,
                    style: _value(),
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                    ],
                    decoration: const InputDecoration.collapsed(
                        hintText: 'per kg'),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _savePrice(),
                    onTapOutside: (_) => _savePrice(),
                  ),
          ),
          _summaryRow('Bags', Text('${t.bags}', style: _value())),
          _summaryRow('Labor', Text(_money.format(t.labor), style: _value())),
          _summaryRow(
              'Total cash', Text(_money.format(t.totalCash), style: _value())),
          _summaryRow(
            'Net',
            Text(
              _money.format(t.net),
              style: _value(
                weight: FontWeight.w700,
                color: GlassLiquidTheme.accentGreen,
              ),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Text(
        'Total cash = Total × Price · Labor = Bags × '
        '${_money.format(labourRate)} · Net = Total cash − Labor '
        '(${p.currency})',
        style: GoogleFonts.poppins(
            fontSize: 11, color: GlassLiquidTheme.textTertiary),
      ),
    ]);
  }

  TextStyle _value({FontWeight weight = FontWeight.w500, Color? color}) =>
      GoogleFonts.poppins(
        fontSize: 15,
        fontWeight: weight,
        color: color ?? GlassLiquidTheme.textPrimary,
      );

  Widget _summaryRow(String label, Widget value) => Row(children: [
        Container(
          width: 200,
          height: _cellHeight,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: _gridLines(),
          child: Text(label,
              style: GoogleFonts.poppins(
                  fontSize: 15, color: GlassLiquidTheme.textPrimary)),
        ),
        Container(
          width: 259,
          height: _cellHeight,
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: _gridLines(),
          child: value,
        ),
      ]);
}

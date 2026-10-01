import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:theye_ui/theye_ui.dart';

import '../config/produce_config.dart';
import '../db/ledgers.dart';
import '../db/produce_database.dart';
import '../models/models.dart';

/// One Point of Entry sheet, laid out as the yard keeps it in Excel: the name
/// over columns of five bag weights, the column total underlined beneath
/// each, then Total, Price, Bags, Labor, Total cash and Net.
///
/// Typing works the way it does in the spreadsheet — a weight and Enter moves
/// down the column, from the bottom of one column to the top of the next, and
/// a new column is always waiting past the last one in use.
class PoeSheetEditor extends StatefulWidget {
  final int sheetId;
  final bool readOnly;

  /// Called once the sheet has been saved and filed.
  final VoidCallback? onSaved;

  const PoeSheetEditor({
    super.key,
    required this.sheetId,
    this.readOnly = false,
    this.onSaved,
  });

  @override
  State<PoeSheetEditor> createState() => _PoeSheetEditorState();
}

class _PoeSheetEditorState extends State<PoeSheetEditor> {
  /// Columns per band. The yard's sheet has six; a seventh column starts a
  /// second band of six underneath rather than running off the screen.
  static const _band = 6;
  static const _cellWidth = 118.0;
  static const _cellHeight = 40.0;

  final _money = NumberFormat('#,##0');
  final _name = TextEditingController();
  final _nameFocus = FocusNode(debugLabel: 'POE name');
  final _price = TextEditingController();
  final List<TextEditingController> _cellText = [];
  final List<FocusNode> _cellFocus = [];

  Map<String, dynamic>? _sheet;
  List<double> _cells = [];
  int? _focused;

  /// Everyone with something outstanding on the side in view, for matching
  /// the sheet to a loan. Empty for staff, who never see loans at all.
  Map<String, double> _owed = {};

  /// Which way the loan runs: goods coming in from a trader the yard
  /// advanced money to, or goods going out to someone the yard borrowed
  /// from. Chosen on the sheet, because the same screen records both.
  LoanSide _side = LoanSide.lent;

  /// The loan this delivery is set against. Picked from the name until the
  /// operator chooses for themselves.
  String? _trader;
  bool _traderChosen = false;

  bool get _locked => widget.readOnly || _sheet?['status'] == 'registered';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    // Leaving mid-entry must not lose the weight being typed. Neither the
    // focus listener nor hasFocus can catch it — the cell's field has already
    // detached its node — but _focused still names the cell, and _saveCell
    // reads the text before its first await.
    if (_focused != null) _saveCell(_focused!);
    _savePrice(reload: false);
    _name.dispose();
    _nameFocus.dispose();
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
    final cells = await Ledgers.cells(d, widget.sheetId);
    // A staff account never learns who owes the yard, so the lookup is not
    // made at all rather than made and then hidden.
    final side = _locked
        ? LoanSide.from(s.first['loan_direction']) 
        : _side;
    final owed = Session.instance.seesLoans
        ? await Ledgers.outstanding(d, side)
        : <String, double>{};
    if (!mounted) return;
    setState(() {
      _sheet = s.first;
      _cells = cells;
      _side = side;
      _owed = owed;
      if (_name.text.isEmpty) _name.text = _sheet!['name'] as String;
      final price = (_sheet!['price_per_kg'] as num).toDouble();
      if (_price.text.isEmpty && price > 0) _price.text = _fmt(price);
      if (_locked) {
        _trader = _sheet!['trader'] as String?;
      } else if (!_traderChosen) {
        _trader = matchTrader(_name.text, _owed.keys);
      }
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

  int get _firstEmpty => _cells.lastIndexWhere((w) => w > 0) + 1;

  void _syncCellFields() {
    while (_cellText.length < _cellCount) {
      final i = _cellText.length;
      _cellText.add(TextEditingController());
      final f = FocusNode(debugLabel: 'POE cell $i');
      f.addListener(() {
        if (!mounted) return;
        if (!f.hasFocus) _saveCell(i);
        setState(() =>
            _focused = f.hasFocus ? i : (_focused == i ? null : _focused));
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
    if (next >= _cellFocus.length) setState(_syncCellFields);
    if (next < _cellFocus.length) _cellFocus[next].requestFocus();
  }

  Future<void> _saveName(String value) async {
    if (_locked) return;
    final d = await ProduceDatabase.instance.db;
    await d.update('poe_sheets', {'name': value.trim().toUpperCase()},
        where: 'id = ?', whereArgs: [widget.sheetId]);
  }

  void _nameChanged(String value) {
    _saveName(value);
    if (!_traderChosen) {
      setState(() => _trader = matchTrader(value, _owed.keys));
    }
  }

  Future<void> _savePrice({bool reload = true}) async {
    if (_locked || _sheet == null) return;
    final d = await ProduceDatabase.instance.db;
    await d.update('poe_sheets', {'price_per_kg': _parse(_price.text)},
        where: 'id = ?', whereArgs: [widget.sheetId]);
    if (reload && mounted) await _load();
  }

  PoeTotals get _totals {
    final base = PoeTotals(
      _cells,
      pricePerKg: _parse(_price.text),
      laborPerBag: (_sheet!['labor_per_bag'] as num).toDouble(),
    );
    final loan = _locked
        ? (_sheet!['loan_settled'] as num).toDouble()
        : (_trader == null ? 0.0 : base.settleable(_owed[_trader] ?? 0));
    return PoeTotals(_cells,
        pricePerKg: base.pricePerKg,
        laborPerBag: base.laborPerBag,
        loan: loan);
  }

  Future<void> _save() async {
    if (_focused != null) await _saveCell(_focused!);
    await _saveName(_name.text);
    await _savePrice(reload: false);
    if (!mounted) return;
    final name = _name.text.trim().toUpperCase();
    final t = _totals;
    final problem = Ledgers.whyNotSavable(name, t);
    if (problem != null) {
      _toast(problem);
      if (name.isEmpty) _nameFocus.requestFocus();
      return;
    }
    final p = ProduceConfig.instance.profile;
    final choice = await showDialog<FiledAs>(
      context: context,
      builder: (ctx) => GlassDialog(
        icon: FontAwesomeIcons.floppyDisk,
        title: 'Save $name',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${t.bags} bags · ${_money.format(t.total)} kg · '
              'Net ${p.currency} ${_money.format(t.net)}',
              style: GoogleFonts.poppins(
                  fontSize: 14, color: GlassLiquidTheme.textPrimary),
            ),
            if (t.loan > 0) ...[
              const SizedBox(height: 6),
              Text(
                _side == LoanSide.lent
                    ? 'Settles ${p.currency} ${_money.format(t.loan)} of '
                        '$_trader\'s loan'
                    : 'Pays down ${p.currency} ${_money.format(t.loan)} we '
                        'owe $_trader',
                style: GoogleFonts.poppins(
                    fontSize: 13, color: GlassLiquidTheme.accentOrange),
              ),
            ],
            const SizedBox(height: 14),
            Text(
              'Where do these goods go? Choose Pending if you are not sure '
              'yet — it can be filed later.',
              style: GoogleFonts.poppins(
                  fontSize: 13, color: GlassLiquidTheme.textSecondary),
            ),
          ],
        ),
        actions: [
          GlassDialogButton(
              label: 'Cancel', onPressed: () => Navigator.pop(ctx)),
          GlassDialogButton(
            label: 'Pending',
            icon: FontAwesomeIcons.hourglassHalf,
            onPressed: () => Navigator.pop(ctx, FiledAs.pending),
          ),
          GlassDialogButton(
            label: 'Onloading',
            icon: FontAwesomeIcons.truckFast,
            onPressed: () => Navigator.pop(ctx, FiledAs.onloading),
          ),
          GlassDialogButton(
            primary: true,
            label: 'Offloading',
            icon: FontAwesomeIcons.truckRampBox,
            onPressed: () => Navigator.pop(ctx, FiledAs.offloading),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    final d = await ProduceDatabase.instance.db;
    final settled = await Ledgers.saveSheet(d,
        sheetId: widget.sheetId,
        filedAs: choice,
        operator: Session.instance.username,
        trader: _trader,
        side: _side);
    await ProduceDatabase.instance.audit(
      Session.instance.username,
      'poe_saved',
      '$name → ${choice.name}, ${t.bags} bags, net ${_money.format(t.net)}'
          '${settled > 0 ? ', settled ${_money.format(settled)} of $_trader' : ''}',
    );
    if (!mounted) return;
    _toast('$name saved to ${_label(choice)}');
    widget.onSaved?.call();
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    if (_sheet == null) return const Center(child: CircularProgressIndicator());
    return SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        GlassPanel(child: _buildGrid()),
        const SizedBox(height: 16),
        GlassPanel(child: _buildSummary()),
      ]),
    );
  }

  Widget _buildGrid() {
    final columnTotals = _totals.columnTotals(_columns);
    final bands = _columns ~/ _band;
    final nameStyle = GoogleFonts.poppins(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.5,
      color: GlassLiquidTheme.textPrimary,
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: FocusTraversalGroup(
        // Down the column first, like Enter in the spreadsheet — the default
        // reading-order policy would Tab across the row instead.
        policy: OrderedTraversalPolicy(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: _cellWidth * _band,
            child: Row(children: [
              Expanded(
                child: _locked
                    ? Text(_name.text,
                        textAlign: TextAlign.center, style: nameStyle)
                    : TextField(
                        controller: _name,
                        focusNode: _nameFocus,
                        autofocus: _name.text.isEmpty,
                        textAlign: TextAlign.center,
                        textCapitalization: TextCapitalization.characters,
                        style: nameStyle,
                        decoration: InputDecoration.collapsed(
                          hintText: 'NAME — e.g. JUDE YELLOW',
                          hintStyle: nameStyle.copyWith(
                              color: GlassLiquidTheme.textTertiary),
                        ),
                        onChanged: _nameChanged,
                        onSubmitted: (_) {
                          final i = _firstEmpty;
                          if (i < _cellFocus.length) {
                            _cellFocus[i].requestFocus();
                          }
                        },
                      ),
              ),
              if (!_locked)
                GlassActionButton(
                  icon: FontAwesomeIcons.floppyDisk,
                  label: 'Save — next client',
                  onPressed: _save,
                ),
            ]),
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
            ? GlassLiquidTheme.accentGreen.withValues(alpha: 0.08)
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
                autofocus: _name.text.isNotEmpty &&
                    i == _firstEmpty &&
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
    final showLoan =
        Session.instance.seesLoans && (t.loan > 0 || _owed.isNotEmpty);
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
                    decoration:
                        const InputDecoration.collapsed(hintText: 'per kg'),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _savePrice(),
                    onTapOutside: (_) => _savePrice(),
                  ),
          ),
          _summaryRow('Bags', Text('${t.bags}', style: _value())),
          _summaryRow('Labor', Text(_money.format(t.labor), style: _value())),
          _summaryRow(
              'Total cash', Text(_money.format(t.totalCash), style: _value())),
          // Shown to everyone when there is one, so Net always adds up on
          // screen -- but only a manager is told whose loan it is. A staff
          // member reading "Net" and paying that out must see the same
          // figure the manager does.
          if (t.loan > 0)
            _summaryRow(
              Session.instance.seesLoans
                  ? '${_side == LoanSide.lent ? 'Loan' : 'We owe'} · $_trader'
                  : 'Deduction',
              Text(_money.format(t.loan),
                  style: _value(color: GlassLiquidTheme.accentOrange)),
            ),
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
      if (showLoan && !_locked) ...[
        _loanPicker(p.currency),
        const SizedBox(height: 10),
      ],
      Text(
        'Total cash = Total × Price · Labor = Bags × '
        '${_money.format(labourRate)} · Net = Total cash − Labor'
        '${t.loan > 0 ? (Session.instance.seesLoans ? ' − Loan' : ' − Deduction') : ''} '
        '(${p.currency})',
        style: GoogleFonts.poppins(
            fontSize: 11, color: GlassLiquidTheme.textTertiary),
      ),
    ]);
  }

  /// Which outstanding loan these goods pay off — found from the name on the
  /// sheet, and changeable when the name does not say.
  ///
  /// Both ways round: goods coming in from a trader the yard advanced money
  /// to, and goods going out of the store to someone the yard borrowed from.
  Widget _loanPicker(String currency) {
    final style = GoogleFonts.poppins(
        fontSize: 13, color: GlassLiquidTheme.textPrimary);
    final label = GoogleFonts.poppins(
        fontSize: 13, color: GlassLiquidTheme.textSecondary);
    final lent = _side == LoanSide.lent;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text('These goods', style: label),
        DropdownButton<LoanSide>(
          value: _side,
          style: style,
          dropdownColor: GlassLiquidTheme.surfaceDialog,
          underline:
              Container(height: 1, color: GlassLiquidTheme.borderStandard),
          items: [
            DropdownMenuItem(
                value: LoanSide.lent,
                child: Text('settle a loan we gave', style: style)),
            DropdownMenuItem(
                value: LoanSide.borrowed,
                child: Text('pay down money we took', style: style)),
          ],
          onChanged: (v) async {
            if (v == null) return;
            setState(() {
              _side = v;
              _trader = null;
              _traderChosen = false;
            });
            await _load();
          },
        ),
        Text(lent ? 'for' : 'from', style: label),
        DropdownButton<String?>(
          value: _trader,
          style: style,
          dropdownColor: GlassLiquidTheme.surfaceDialog,
          underline:
              Container(height: 1, color: GlassLiquidTheme.borderStandard),
          items: [
            DropdownMenuItem<String?>(
                value: null, child: Text('nobody', style: style)),
            for (final e in _owed.entries)
              DropdownMenuItem<String?>(
                value: e.key,
                child: Text(
                    '${e.key} — ${lent ? 'owes' : 'we owe'} '
                    '$currency ${_money.format(e.value)}',
                    style: style),
              ),
          ],
          onChanged: (v) => setState(() {
            _trader = v;
            _traderChosen = true;
          }),
        ),
      ],
    );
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
              overflow: TextOverflow.ellipsis,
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

String _label(FiledAs f) => switch (f) {
      FiledAs.offloading => 'Offloading',
      FiledAs.onloading => 'Onloading',
      FiledAs.pending => 'Pending',
    };

/// A saved POE sheet on its own screen — opened from Offloading, Onloading or
/// the pending list. A pending sheet can be filed from here.
class PoeSheetScreen extends StatefulWidget {
  final int sheetId;
  const PoeSheetScreen({super.key, required this.sheetId});

  @override
  State<PoeSheetScreen> createState() => _PoeSheetScreenState();
}

class _PoeSheetScreenState extends State<PoeSheetScreen> {
  Map<String, dynamic>? _sheet;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await ProduceDatabase.instance.db;
    final s = await d.query('poe_sheets',
        where: 'id = ?', whereArgs: [widget.sheetId]);
    if (mounted) setState(() => _sheet = s.first);
  }

  Future<void> _file(FiledAs to) async {
    final d = await ProduceDatabase.instance.db;
    await Ledgers.fileSheet(d, widget.sheetId, to);
    await ProduceDatabase.instance.audit(Session.instance.username,
        'poe_filed', '${_sheet!['name']} → ${to.name}');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${_sheet!['name']} filed to ${_label(to)}')));
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final s = _sheet;
    final filed = s?['filed_as'] as String?;
    final pending = s != null && (filed == null || filed == 'pending');
    return Consumer<ThemeProvider>(
      builder: (context, themeProvider, _) => Scaffold(
        body: Container(
          decoration: BoxDecoration(gradient: themeProvider.backgroundGradient),
          child: SafeArea(
            child: s == null
                ? const Center(child: CircularProgressIndicator())
                : GlassScreen(
                    header: GlassHeader(
                      icon: FontAwesomeIcons.clipboardList,
                      title: 'POE · ${s['name']}',
                      pill: pending
                          ? 'Pending'
                          : _label(FiledAs.values.byName(filed!)),
                      actions: [
                        GlassActionButton(
                          icon: FontAwesomeIcons.arrowLeft,
                          label: 'Back',
                          onPressed: () => Navigator.pop(context),
                        ),
                        if (pending) ...[
                          GlassActionButton(
                            icon: FontAwesomeIcons.truckRampBox,
                            label: 'File as Offloading',
                            onPressed: () => _file(FiledAs.offloading),
                          ),
                          GlassActionButton(
                            icon: FontAwesomeIcons.truckFast,
                            label: 'File as Onloading',
                            onPressed: () => _file(FiledAs.onloading),
                          ),
                        ],
                      ],
                    ),
                    child: PoeSheetEditor(sheetId: widget.sheetId, readOnly: true),
                  ),
          ),
        ),
      ),
    );
  }
}

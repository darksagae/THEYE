import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import 'glass_liquid_theme.dart';
import 'glass_ui.dart';

/// One column of a [GlassMarkGrid] — a subject, a paper, a component.
typedef GlassMarkColumn = ({String title, String subtitle});

/// One row — a student. [id] is whatever the caller keys its data by and comes
/// straight back on every edit.
typedef GlassMarkRow = ({int id, String title, String subtitle});

/// A single edit, reported the moment it is typed.
///
/// [valid] is false while the cell holds something that is not a mark — "8o"
/// for 80, or 120. The value is *not* discarded and the field is *not* reset:
/// somebody mid-keystroke has typed "1" on the way to "15", and a grid that
/// snatched that back would be unusable. The caller keeps count of invalid
/// cells and refuses to save while any remain.
typedef GlassMarkEdit = ({
  int rowId,
  int columnIndex,
  double? value,
  bool valid,
});

/// A spreadsheet for a class: students down, subjects across, one Save.
///
/// The alternative — and what several of these products did first — is a
/// dialog per mark. Thirty students by eight subjects is two hundred and forty
/// dialogs, each one a click to open, a number, and a click to close. A class
/// teacher with a pile of scripts does not do that; they keep the marks in a
/// book, which is the thing the software was supposed to replace.
///
/// So every cell is a field, tabbing moves between them, and the row total
/// updates as it is typed. Nothing is written to the database until the caller
/// saves, which is what makes it safe to type across a whole class before
/// looking up.
///
/// **An empty cell is empty, not zero.** It comes back as a null value, and the
/// total is the sum of what is actually there. "Not marked yet" and "scored
/// nothing" are different facts about a child and only one of them belongs on
/// a report card.
class GlassMarkGrid extends StatefulWidget {
  const GlassMarkGrid({
    super.key,
    required this.columns,
    required this.rows,
    required this.values,
    required this.onChanged,
    this.max = 100,
    this.totalHeader = 'Total',
    this.showTotal = true,
    this.codeFor,
    this.enabledAt,
    this.generation,
    this.nameColumnWidth = 210,
    this.columnWidth = 96,
  });

  final List<GlassMarkColumn> columns;
  final List<GlassMarkRow> rows;

  /// The marks already recorded, keyed by row id and column index. Cells not
  /// present start empty.
  final Map<(int, int), double> values;

  final ValueChanged<GlassMarkEdit> onChanged;

  /// The top of the scale. Anything above it is a typo, not a mark.
  final double max;

  final String totalHeader;
  final bool showTotal;

  /// The grade or achievement level for a mark, drawn small under the field.
  /// Null leaves the cells bare, which is right where a scale has no letters.
  final String Function(double score)? codeFor;

  /// Whether a cell can be typed in at all. Used where a column does not apply
  /// to every row — a subject with one paper has no Paper 2 to mark, and a
  /// disabled cell says so where a blank one would look like an oversight.
  final bool Function(int rowId, int columnIndex)? enabledAt;

  /// Change this to throw away what is typed and start again from [values].
  ///
  /// **The grid deliberately does not watch [values] itself.** The parent
  /// rebuilds on every keystroke — that is how it counts unsaved changes — and
  /// a map literal built inside `build` is a new object each time. A grid that
  /// reset whenever that object changed would discard the character just typed
  /// on the way in: the field would snap back to what was in the database, the
  /// row total would never move, and only the parent's count of edits would
  /// climb. Which is exactly what it did before this existed.
  ///
  /// Pass something that changes only when the underlying marks are genuinely
  /// reloaded — a counter bumped after a save, say. Adding or removing rows or
  /// columns resets it on its own.
  final Object? generation;

  final double nameColumnWidth;
  final double columnWidth;

  @override
  State<GlassMarkGrid> createState() => _GlassMarkGridState();
}

class _GlassMarkGridState extends State<GlassMarkGrid> {
  /// One controller per cell, made on demand and kept until the grid goes.
  final _controllers = <(int, int), TextEditingController>{};

  /// The live value of every cell, seeded from what was passed in and updated
  /// as it is typed — so the row total is right the instant a mark lands,
  /// rather than after a save and a reload.
  final _live = <(int, int), double>{};

  final _invalid = <(int, int)>{};

  @override
  void initState() {
    super.initState();
    _live.addAll(widget.values);
  }

  @override
  void didUpdateWidget(GlassMarkGrid old) {
    super.didUpdateWidget(old);
    // A genuine reload — a different class, term or component, or a save that
    // has been written back. The controllers hold the previous set of marks and
    // have to be rebuilt, or the second class inherits the first one's numbers.
    //
    // Note what is *not* checked: [values]. See the comment on [generation] —
    // watching it throws away every character as it is typed.
    final sameRows =
        old.rows.length == widget.rows.length &&
        !Iterable<int>.generate(
          widget.rows.length,
        ).any((i) => old.rows[i].id != widget.rows[i].id);
    final sameColumns = old.columns.length == widget.columns.length;

    if (widget.generation != old.generation || !sameRows || !sameColumns) {
      for (final controller in _controllers.values) {
        controller.dispose();
      }
      _controllers.clear();
      _invalid.clear();
      _live
        ..clear()
        ..addAll(widget.values);
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _controllerFor((int, int) key) =>
      _controllers.putIfAbsent(
        key,
        () => TextEditingController(text: _text(widget.values[key])),
      );

  static String _text(double? value) => value == null
      ? ''
      : value == value.roundToDouble()
      ? value.round().toString()
      : value.toStringAsFixed(1);

  void _typed((int, int) key, String raw) {
    final text = raw.trim();
    double? value;
    var valid = true;

    if (text.isEmpty) {
      value = null;
    } else {
      final parsed = double.tryParse(text);
      if (parsed == null || parsed < 0 || parsed > widget.max) {
        valid = false;
      } else {
        value = parsed;
      }
    }

    setState(() {
      if (valid) {
        _invalid.remove(key);
        if (value == null) {
          _live.remove(key);
        } else {
          _live[key] = value;
        }
      } else {
        _invalid.add(key);
        _live.remove(key);
      }
    });

    widget.onChanged((
      rowId: key.$1,
      columnIndex: key.$2,
      value: value,
      valid: valid,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return GlassPanel(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _header(),
            const SizedBox(height: 6),
            for (final (index, row) in widget.rows.indexed) _row(index, row),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final heading = GoogleFonts.poppins(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: GlassLiquidTheme.textPrimary,
    );
    final sub = GoogleFonts.poppins(
      fontSize: 10,
      color: GlassLiquidTheme.textTertiary,
    );

    return Container(
      padding: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: GlassLiquidTheme.borderSubtle),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          SizedBox(
            width: widget.nameColumnWidth,
            child: Text('Student', style: heading),
          ),
          for (final column in widget.columns)
            SizedBox(
              width: widget.columnWidth,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    column.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: heading,
                  ),
                  if (column.subtitle.isNotEmpty)
                    Text(column.subtitle, style: sub),
                ],
              ),
            ),
          if (widget.showTotal)
            SizedBox(
              width: 96,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.totalHeader, style: heading),
                  Text(
                    '/${(widget.max * widget.columns.length).round()}',
                    style: sub,
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _row(int index, GlassMarkRow row) {
    final scores = <double>[
      for (var c = 0; c < widget.columns.length; c++)
        if (_live[(row.id, c)] case final s?) s,
    ];
    final total = scores.isEmpty ? null : scores.reduce((a, b) => a + b);

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(
        // Banded, because reading along a row of eight identical boxes to the
        // right student is exactly where a mark goes in the wrong line.
        color: index.isOdd ? GlassLiquidTheme.surfaceWash : null,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          SizedBox(
            width: widget.nameColumnWidth,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${index + 1}.  ${row.title}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: GlassLiquidTheme.textPrimary,
                    ),
                  ),
                  if (row.subtitle.isNotEmpty)
                    Text(
                      row.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.robotoMono(
                        fontSize: 10,
                        color: GlassLiquidTheme.textTertiary,
                      ),
                    ),
                ],
              ),
            ),
          ),
          for (var c = 0; c < widget.columns.length; c++)
            SizedBox(width: widget.columnWidth, child: _cell(row.id, c)),
          if (widget.showTotal)
            SizedBox(
              width: 96,
              child: Text(
                total == null ? '—' : _text(total),
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: total == null
                      ? GlassLiquidTheme.textDisabled
                      : GlassLiquidTheme.textPrimary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _cell(int rowId, int columnIndex) {
    final key = (rowId, columnIndex);
    final enabled = widget.enabledAt?.call(rowId, columnIndex) ?? true;
    if (!enabled) {
      return Padding(
        padding: const EdgeInsets.only(right: 10),
        child: SizedBox(
          height: 38,
          child: Center(
            child: Text(
              'n/a',
              style: TextStyle(color: GlassLiquidTheme.textDisabled),
            ),
          ),
        ),
      );
    }

    final bad = _invalid.contains(key);
    final score = _live[key];
    final code = score == null ? null : widget.codeFor?.call(score);

    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: widget.columnWidth - 10,
            height: 36,
            child: TextField(
              controller: _controllerFor(key),
              onChanged: (raw) => _typed(key, raw),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
              ],
              textAlign: TextAlign.center,
              style: GoogleFonts.poppins(
                fontSize: 13,
                color: bad
                    ? GlassLiquidTheme.accentRed
                    : GlassLiquidTheme.textPrimary,
              ),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 8,
                ),
                filled: true,
                fillColor: GlassLiquidTheme.surfaceSunken,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(9),
                  borderSide: BorderSide(
                    color: bad
                        ? GlassLiquidTheme.accentRed
                        : GlassLiquidTheme.borderSubtle,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(9),
                  borderSide: BorderSide(
                    color: bad
                        ? GlassLiquidTheme.accentRed
                        : GlassLiquidTheme.accentBlue,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 13,
            child: code == null
                ? null
                : Center(
                    child: Text(
                      code,
                      style: GoogleFonts.poppins(
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                        color: GlassLiquidTheme.accentBlue,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

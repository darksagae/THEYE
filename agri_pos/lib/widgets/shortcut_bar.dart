import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/shortcuts.dart';
import 'glass_ui.dart';

/// Tally's button bar: the strip down the right edge listing every key that is
/// live on this screen. It is the whole reason Tally users know the shortcuts —
/// the keys are on screen while they work, so they are learnt by repetition
/// instead of by looking them up. Rows are clickable too, so a new worker can
/// mouse the same action and read the key on the way past.
class ShortcutButtonBar extends StatelessWidget {
  /// Contextual keys published by the visible screen.
  final List<PosAction> screenActions;

  /// Keys that work from anywhere — Go To, Help, Back, Log out.
  final List<PosAction> globalActions;

  const ShortcutButtonBar({
    super.key,
    required this.screenActions,
    required this.globalActions,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 178,
      padding: const EdgeInsets.fromLTRB(0, 20, 20, 20),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withOpacity(0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (screenActions.isNotEmpty) ...[
                  const _BarHeading('This screen'),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final a in screenActions) _BarRow(action: a),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                const _BarHeading('Anywhere'),
                for (final a in globalActions) _BarRow(action: a),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BarHeading extends StatelessWidget {
  final String text;
  const _BarHeading(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: GoogleFonts.poppins(
          fontSize: 10,
          letterSpacing: 1.1,
          fontWeight: FontWeight.w600,
          color: Colors.white.withOpacity(0.45),
        ),
      ),
    );
  }
}

class _BarRow extends StatefulWidget {
  final PosAction action;
  const _BarRow({required this.action});

  @override
  State<_BarRow> createState() => _BarRowState();
}

class _BarRowState extends State<_BarRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final a = widget.action;
    final live = a.enabled;
    final hot = _hover && live;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: MouseRegion(
        cursor: live ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: a.onInvoke,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
            decoration: BoxDecoration(
              color: hot ? kGlassHoverFill : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: hot ? kGlassHoverBorder : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 60),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: KeyCap(a.keyLabel, dim: !live, inverted: hot),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    a.label,
                    style: GoogleFonts.poppins(
                      fontSize: 11.5,
                      color: hot
                          ? Colors.black
                          : Colors.white.withOpacity(live ? 0.85 : 0.3),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The little printed key — 'F8', 'Alt+C'. Used by the button bar, the sidebar
/// and the help sheet so a key looks identical everywhere it appears.
class KeyCap extends StatelessWidget {
  final String label;
  final bool dim;
  final bool inverted;

  const KeyCap(
    this.label, {
    super.key,
    this.dim = false,
    this.inverted = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = inverted
        ? Colors.black.withOpacity(0.75)
        : Colors.white.withOpacity(dim ? 0.3 : 0.8);
    return Container(
      constraints: const BoxConstraints(minWidth: 34),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: inverted
            ? Colors.black.withOpacity(0.06)
            : Colors.white.withOpacity(dim ? 0.04 : 0.11),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: inverted
              ? Colors.black.withOpacity(0.15)
              : Colors.white.withOpacity(dim ? 0.08 : 0.22),
        ),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: GoogleFonts.robotoMono(
          fontSize: 10,
          height: 1.2,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// F1 — the full map
// ---------------------------------------------------------------------------

/// The whole keyboard, grouped the way it is learnt: sections, then the keys
/// that work everywhere, then whatever the current screen has added.
Future<void> showShortcutHelp(
  BuildContext context, {
  required List<PosSection> sections,
  required List<PosAction> screenActions,
  required List<PosAction> globalActions,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => GlassDialog(
      icon: FontAwesomeIcons.keyboard,
      title: 'Keyboard',
      width: 720,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Function keys pick a section from anywhere, even mid-entry. '
            'Alt keys act on the screen in front of you. Esc always steps back.',
            style: GoogleFonts.poppins(
              fontSize: 12,
              color: Colors.white.withOpacity(0.6),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _HelpGroup(
                  title: 'Sections',
                  rows: [for (final s in sections) (s.keyLabel, s.title, true)],
                ),
              ),
              const SizedBox(width: 28),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _HelpGroup(
                      title: 'Anywhere',
                      rows: [
                        for (final a in globalActions)
                          (a.keyLabel, a.label, a.enabled),
                        ('Ctrl+1…9', 'Nth section in the sidebar', true),
                      ],
                    ),
                    if (screenActions.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      _HelpGroup(
                        title: 'This screen',
                        rows: [
                          for (final a in screenActions)
                            (a.keyLabel, a.label, a.enabled),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        GlassDialogButton(
          primary: true,
          label: 'Close',
          onPressed: () => Navigator.pop(context),
        ),
      ],
    ),
  );
}

class _HelpGroup extends StatelessWidget {
  final String title;
  final List<(String, String, bool)> rows;

  const _HelpGroup({required this.title, required this.rows});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _BarHeading(title),
        for (final (key, label, live) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                KeyCap(key, dim: !live),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    style: GoogleFonts.poppins(
                      fontSize: 12,
                      color: Colors.white.withOpacity(live ? 0.85 : 0.35),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Alt+G — Go To
// ---------------------------------------------------------------------------

/// TallyPrime's Go To: type two or three letters of any section and press
/// Enter. It is the escape hatch that makes the rest of the map optional —
/// nobody has to remember that Expenses is F5 if Alt+G, "exp", Enter works.
Future<void> showGoToPalette(
  BuildContext context, {
  required List<PosSection> sections,
  required ValueChanged<PosSection> onSelect,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => _GoToPalette(sections: sections, onSelect: onSelect),
  );
}

class _GoToPalette extends StatefulWidget {
  final List<PosSection> sections;
  final ValueChanged<PosSection> onSelect;

  const _GoToPalette({required this.sections, required this.onSelect});

  @override
  State<_GoToPalette> createState() => _GoToPaletteState();
}

class _GoToPaletteState extends State<_GoToPalette> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  int _highlighted = 0;

  List<PosSection> get _matches =>
      widget.sections.where((s) => s.matches(_controller.text)).toList();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _move(int delta) {
    final list = _matches;
    if (list.isEmpty) return;
    setState(
      () => _highlighted = (_highlighted + delta).clamp(0, list.length - 1),
    );
  }

  void _accept() {
    final list = _matches;
    if (list.isEmpty) return;
    Navigator.pop(context);
    widget.onSelect(list[_highlighted]);
  }

  /// Arrows and Enter are handled here rather than by the text field so the
  /// cursor never has to leave the query box — the same feel as Tally's list.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _move(1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        _move(-1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.numpadEnter:
        _accept();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _matches;
    if (_highlighted >= list.length)
      _highlighted = list.isEmpty ? 0 : list.length - 1;

    return GlassDialog(
      icon: FontAwesomeIcons.magnifyingGlassArrowRight,
      title: 'Go To',
      width: 520,
      content: Focus(
        onKeyEvent: _onKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _controller,
              focusNode: _focus,
              autofocus: true,
              style: GoogleFonts.poppins(color: Colors.white, fontSize: 15),
              onChanged: (_) => setState(() => _highlighted = 0),
              onSubmitted: (_) => _accept(),
              decoration: InputDecoration(
                hintText: 'Type a section — sale, stock, expense…',
                hintStyle: GoogleFonts.poppins(
                  color: Colors.white.withOpacity(0.35),
                  fontSize: 14,
                ),
                prefixIcon: const Icon(Icons.search, color: Colors.white54),
                filled: true,
                fillColor: Colors.white.withOpacity(0.06),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.white.withOpacity(0.2)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.white.withOpacity(0.2)),
                ),
              ),
            ),
            const SizedBox(height: 14),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'Nothing matches that',
                    style: GoogleFonts.poppins(
                      color: Colors.white.withOpacity(0.4),
                      fontSize: 13,
                    ),
                  ),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      for (var i = 0; i < list.length; i++)
                        _GoToRow(
                          section: list[i],
                          highlighted: i == _highlighted,
                          onTap: () {
                            setState(() => _highlighted = i);
                            _accept();
                          },
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Row(
              children: [
                const KeyCap('Up'),
                const SizedBox(width: 4),
                const KeyCap('Down'),
                const SizedBox(width: 8),
                Text(
                  'move',
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.white.withOpacity(0.45),
                  ),
                ),
                const SizedBox(width: 16),
                const KeyCap('Enter'),
                const SizedBox(width: 8),
                Text(
                  'open',
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.white.withOpacity(0.45),
                  ),
                ),
                const SizedBox(width: 16),
                const KeyCap('Esc'),
                const SizedBox(width: 8),
                Text(
                  'close',
                  style: GoogleFonts.poppins(
                    fontSize: 11,
                    color: Colors.white.withOpacity(0.45),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GoToRow extends StatelessWidget {
  final PosSection section;
  final bool highlighted;
  final VoidCallback onTap;

  const _GoToRow({
    required this.section,
    required this.highlighted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: GestureDetector(
        onTap: onTap,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: highlighted ? kGlassHoverFill : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: highlighted
                    ? kGlassHoverBorder
                    : Colors.white.withOpacity(0.08),
              ),
            ),
            child: Row(
              children: [
                FaIcon(
                  section.icon,
                  size: 14,
                  color: highlighted ? Colors.black : Colors.white70,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    section.title,
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      fontWeight: highlighted
                          ? FontWeight.w600
                          : FontWeight.normal,
                      color: highlighted ? Colors.black : Colors.white,
                    ),
                  ),
                ),
                KeyCap(section.keyLabel, inverted: highlighted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

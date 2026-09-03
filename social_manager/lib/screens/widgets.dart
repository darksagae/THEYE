import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';
import 'package:theye_ui/theme.dart';

/// A labelled dropdown, glass-styled.
///
/// Pills are the right control for four things and the wrong one for forty.
/// A business running six accounts across four platforms scrolls a row of
/// pills off the side of the screen — which is a filter nobody can see the
/// end of.
class GlassSelect<T> extends StatelessWidget {
  const GlassSelect({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.width = 208,
  });

  final String label;
  final T value;

  /// Value and the text shown for it, in the order they should appear.
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  final double width;

  @override
  Widget build(BuildContext context) {
    // A value not in the list would throw inside DropdownButton, which is easy
    // to hit for a beat while a screen reloads its options.
    final known = options.any((o) => o.$1 == value);

    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: GlassLiquidTheme.caption.copyWith(
              color: GlassLiquidTheme.textTertiary,
            ),
          ),
          const SizedBox(height: 4),
          Container(
            height: 42,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(
                GlassLiquidTheme.radiusMedium,
              ),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                value: known ? value : null,
                isExpanded: true,
                isDense: true,
                borderRadius: BorderRadius.circular(
                  GlassLiquidTheme.radiusMedium,
                ),
                dropdownColor: const Color(0xFF1C2233),
                icon: Icon(
                  Icons.expand_more,
                  size: 18,
                  color: GlassLiquidTheme.textTertiary,
                ),
                style: GlassLiquidTheme.bodyMedium.copyWith(
                  color: GlassLiquidTheme.textPrimary,
                ),
                items: [
                  for (final (optionValue, optionLabel) in options)
                    DropdownMenuItem<T>(
                      value: optionValue,
                      child: Text(
                        optionLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) onChanged(v);
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A row of [GlassSelect]s that wraps rather than overflowing.
class FilterBar extends StatelessWidget {
  const FilterBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: GlassLiquidTheme.spacingMedium,
      runSpacing: GlassLiquidTheme.spacingSmall,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: children,
    );
  }
}

/// A name on a coloured disc.
///
/// Used for connected accounts, where a platform avatar would mean fetching
/// and caching somebody's profile picture from four APIs for decoration. The
/// colour is derived from the name, so the same account is the same colour
/// every time — which is what makes it scannable rather than merely coloured.
class InitialsAvatar extends StatelessWidget {
  const InitialsAvatar({super.key, required this.name, this.size = 38});

  final String name;
  final double size;

  static const _palette = [
    Color(0xFF3B6FD4),
    Color(0xFF2FA37A),
    Color(0xFFB4643C),
    Color(0xFF7A4FB0),
    Color(0xFFB03C5A),
    Color(0xFF3C8FB0),
    Color(0xFF8A7A2F),
  ];

  static String initialsOf(String name) {
    final words = name.trim().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      final w = words.first;
      return (w.length == 1 ? w : w.substring(0, 2)).toUpperCase();
    }
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final hash = name.codeUnits.fold<int>(0, (a, b) => a + b);
    final colour = _palette[hash % _palette.length];

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.85),
        shape: BoxShape.circle,
      ),
      child: Text(
        initialsOf(name),
        style: GlassLiquidTheme.caption.copyWith(
          fontSize: size * 0.34,
          fontWeight: FontWeight.w700,
          color: GlassLiquidTheme.textPrimary,
        ),
      ),
    );
  }
}

/// A tinted panel that says one thing plainly.
///
/// Pulled out of the queue and dashboard screens once the worker gave three
/// more places the same need: state a fact the operator would otherwise only
/// discover when something failed at six in the morning.
class NoteCard extends StatelessWidget {
  const NoteCard({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.accent,
  });

  final IconData icon;
  final String title;
  final String body;

  /// Null means the default blue.
  ///
  /// Nullable rather than defaulted because the theme's colours stopped being
  /// compile-time constants when light mode arrived, and a const constructor
  /// cannot default a parameter to something resolved at run time. Keeping the
  /// constructor const matters more than the terser signature: every call site
  /// builds one of these inside a const tree.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final accent = this.accent ?? GlassLiquidTheme.accentBlue;
    return Container(
      padding: const EdgeInsets.all(GlassLiquidTheme.spacingMedium),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: accent),
          const SizedBox(width: GlassLiquidTheme.spacingMedium),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GlassLiquidTheme.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body,
                  style: GlassLiquidTheme.caption.copyWith(
                    height: 1.45,
                    color: GlassLiquidTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

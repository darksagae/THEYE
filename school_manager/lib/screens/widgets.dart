import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';
import 'package:theye_ui/theme.dart';

/// A labelled dropdown, glass-styled.
///
/// Pills are the right control for four terms and the wrong one for forty. A
/// school open five years has fifteen terms and eight classes, and a row of
/// pills for either scrolls off the side of the screen — which is a filter
/// nobody can see the end of.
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

/// Somebody's initials on a coloured disc.
///
/// This product stores no photographs, and it is not going to start: a primary
/// register holding pictures of children is a different thing to secure than
/// one holding names, and nothing here needs it. Initials on a stable colour
/// give a register that is scannable down the left edge without any of that.
///
/// The colour comes from the name, so the same child is the same colour every
/// time — which is what makes it useful rather than decorative.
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

/// The place-marker on a ranked list: gold, silver, bronze, then a plain
/// number.
///
/// Only the top three are coloured, and only because that is the part of a
/// ranked sheet anybody looks at first. Colouring all forty would say nothing.
class PositionBadge extends StatelessWidget {
  const PositionBadge({super.key, required this.position});

  /// Null for a pupil with no marks — shown as a dash, because they are on the
  /// list but not placed on it.
  final int? position;

  @override
  Widget build(BuildContext context) {
    final place = position;
    final colour = switch (place) {
      1 => const Color(0xFFD9A441),
      2 => const Color(0xFF9AA3AE),
      3 => const Color(0xFFB4643C),
      _ => null,
    };

    if (place == null) {
      return SizedBox(
        width: 28,
        child: Text('—', style: TextStyle(color: GlassLiquidTheme.textTertiary)),
      );
    }
    if (colour == null) {
      return SizedBox(
        width: 28,
        child: Text(
          '$place',
          style: GlassLiquidTheme.bodyMedium.copyWith(
            color: GlassLiquidTheme.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }
    return Container(
      width: 26,
      height: 26,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
      child: Text(
        '$place',
        style: GlassLiquidTheme.caption.copyWith(
          fontWeight: FontWeight.w700,
          color: GlassLiquidTheme.textPrimary,
        ),
      ),
    );
  }
}

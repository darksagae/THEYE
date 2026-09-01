import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';
import 'package:theye_ui/theme.dart';

/// A selectable pill. `GlassChip` in theye_ui is a static badge — it takes a
/// colour and no tap handler — and this product needs a selectable one on
/// nearly every screen.
class SelectablePill extends StatelessWidget {
  const SelectablePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.accent,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  /// Lets O-level and A-level read as different at a glance, which matters on
  /// a screen listing both.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final colour = accent ?? GlassLiquidTheme.accentBlue;
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? colour.withValues(alpha: 0.28)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          border: Border.all(
            color: selected ? colour : Colors.white.withValues(alpha: 0.16),
          ),
        ),
        child: Text(
          label,
          style: GlassLiquidTheme.bodyMedium.copyWith(
            color: GlassLiquidTheme.textPrimary,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}

/// A labelled dropdown, glass-styled.
///
/// Pills are the right control for four terms and the wrong one for forty.
/// A school that has been open five years has fifteen terms, seven classes and
/// twenty subjects, and every one of those selectors was a row of pills that
/// scrolled sideways off the screen — which is a filter nobody can see the end
/// of. Anything that grows without bound gets one of these instead.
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
    // A value that is not in the list would throw inside DropdownButton, which
    // is easy to hit for a beat while a screen reloads its options.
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

/// The place-marker on a ranked list: gold, silver, bronze, then a plain
/// number.
///
/// Only the top three are coloured, and only because that is the part of a
/// ranked sheet anybody looks at first. Colouring all thirty would say nothing.
class PositionBadge extends StatelessWidget {
  const PositionBadge({super.key, required this.position});

  /// Null for a student with no marks — a dash, because they are on the list
  /// but not placed on it.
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

/// Someone's photograph, or their initials.
///
/// Photos are **optional everywhere in this product**. A school that
/// photographs nobody sees a tidy screen of initials rather than a wall of
/// grey silhouettes, and one that photographs half its students sees a mix
/// that still reads as a list. The fallback is never a bundled image — same
/// rule as the company logo, for the same reason.
///
/// Built on [CompanyLogo] from theye_ui, which is already config-agnostic: it
/// takes a bytes loader and initials and knows nothing about what it is
/// showing. That is the whole reason it can be reused for a person.
class PersonPhoto extends StatelessWidget {
  const PersonPhoto({
    super.key,
    required this.name,
    this.photoPath,
    this.size = 40,
  });

  final String name;
  final String? photoPath;
  final double size;

  static String initialsOf(String name) {
    final words = name.trim().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isEmpty) return '';
    if (words.length == 1) {
      final w = words.first;
      return (w.length == 1 ? w : w.substring(0, 2)).toUpperCase();
    }
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  Future<Uint8List?> _load() async {
    final path = photoPath;
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    return file.readAsBytes();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size / 2),
      child: SizedBox(
        width: size,
        height: size,
        child: CompanyLogo(
          // Keyed on the path so swapping a photo repaints rather than showing
          // the previous person's face from a cached future.
          key: ValueKey(photoPath),
          loadBytes: _load,
          initials: initialsOf(name),
          width: size,
          height: size,
          fit: BoxFit.cover,
          fallbackIcon: Icons.person_outline,
        ),
      ),
    );
  }
}

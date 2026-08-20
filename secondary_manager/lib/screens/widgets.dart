import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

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
            color: Colors.white,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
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

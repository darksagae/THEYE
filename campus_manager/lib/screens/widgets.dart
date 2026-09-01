import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';
import 'package:theye_ui/theme.dart';

/// A selectable pill.
///
/// `GlassChip` in theye_ui is a static badge — it takes a colour and no tap
/// handler — and this product needs a selectable one on four screens. Local
/// rather than pushed into the shared package, because the shared widget set
/// belongs to every product and this has only ever been wanted here and in
/// School.
class SelectablePill extends StatelessWidget {
  const SelectablePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? GlassLiquidTheme.accentBlue.withValues(alpha: 0.28)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          border: Border.all(
            color: selected
                ? GlassLiquidTheme.accentBlue
                : Colors.white.withValues(alpha: 0.16),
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

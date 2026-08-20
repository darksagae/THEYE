import 'package:flutter/material.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';


/// The setup wizard's one School-specific step.
///
/// It used to ask primary or secondary. It no longer asks, because there is
/// no longer a choice to make: a Ugandan secondary school runs O-level and
/// A-level side by side under two different assessment regimes, and that does
/// not fit behind a setting on a product whose report card carries an
/// aggregate. So the step *states* what this product is, at the moment a
/// school is deciding whether it has the right one — which is far cheaper
/// than finding out after a term of marks.
class LevelStep extends StatelessWidget {
  const LevelStep({super.key});

  /// Wraps this into the record shape `PosSetupWizard.extraSteps` takes.
  static PosSetupStep asStep() => (
    label: 'School',
    heading: 'This is for a primary school',
    blurb: 'Make sure it is the right product before you enter anything.',
    body: const LevelStep(),
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Pupils belong to classes. Report cards carry an aggregate over the '
          'best four subjects, and a division — which is how PLE still '
          'reports.',
          style: GlassLiquidTheme.bodyMedium.copyWith(
            height: 1.5,
            color: GlassLiquidTheme.textSecondary,
          ),
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        Text(
          'A secondary school needs Secondary Management. It is a separate '
          'product because S1-S4 and S5-S6 are assessed under two different '
          'regimes at the same time: 20% school-based plus 80% UNEB with '
          'achievement levels at O-level, and 100% examination with points at '
          'A-level. Neither carries an aggregate or a division.',
          style: GlassLiquidTheme.caption.copyWith(
            height: 1.4,
            color: GlassLiquidTheme.textTertiary,
          ),
        ),
        const SizedBox(height: GlassLiquidTheme.spacingSmall),
        Text(
          'A university or tertiary institution needs Campus Management, '
          'which has programmes and courses rather than classes, and a '
          'credit-weighted GPA rather than an average.',
          style: GlassLiquidTheme.caption.copyWith(
            height: 1.4,
            color: GlassLiquidTheme.textTertiary,
          ),
        ),
      ],
    );
  }
}

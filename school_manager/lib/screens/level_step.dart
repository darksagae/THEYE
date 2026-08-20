import 'package:flutter/material.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';

/// The setup wizard's one School-specific question.
///
/// Asked at first run rather than left to be discovered in Settings, because
/// it decides what a class is called and whether report cards carry an
/// aggregate — and a school that enters a term of marks before finding the
/// setting has already printed the wrong document.
///
/// It defaults to primary, which is what this product silently was before the
/// setting existed.
class LevelStep extends StatefulWidget {
  const LevelStep({super.key});

  /// Wraps this into the record shape `PosSetupWizard.extraSteps` takes.
  static PosSetupStep asStep() => (
    label: 'School',
    heading: 'What kind of school is this?',
    blurb:
        'It sets the vocabulary and how results are reported. You can change '
        'it later in Settings.',
    body: const LevelStep(),
  );

  @override
  State<LevelStep> createState() => _LevelStepState();
}

class _LevelStepState extends State<LevelStep> {
  String _level = SchoolDatabase.levelPrimary;

  @override
  void initState() {
    super.initState();
    // Written straight away rather than on Next, because the wizard's shared
    // steps own their own saving and there is no hook to join in on.
    _save();
  }

  Future<void> _save() => SchoolDatabase.instance.setLevel(_level);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        GlassSegmented<String>(
          selected: _level,
          options: const [
            (SchoolDatabase.levelPrimary, 'Primary', Icons.child_care),
            (SchoolDatabase.levelSecondary, 'Secondary', Icons.school),
          ],
          onChanged: (value) {
            setState(() => _level = value);
            _save();
          },
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        Text(
          _level == SchoolDatabase.levelPrimary
              ? 'Pupils belong to classes. Report cards carry an aggregate '
                    'over the best four subjects, and a division.'
              : 'Students belong to streams. No aggregate and no division — '
                    'UNEB removed both from UCE under the competency-based '
                    'curriculum.',
          style: GlassLiquidTheme.bodyMedium.copyWith(
            height: 1.5,
            color: GlassLiquidTheme.textSecondary,
          ),
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        Text(
          'Running a university or a tertiary institution? That is a different '
          'product — Campus Management — because a university has programmes '
          'and courses rather than classes, and a credit-weighted GPA rather '
          'than an average.',
          style: GlassLiquidTheme.caption.copyWith(
            height: 1.4,
            color: GlassLiquidTheme.textTertiary,
          ),
        ),
      ],
    );
  }
}

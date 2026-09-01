import 'package:flutter/material.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';
import 'package:theye_ui/theme.dart';

/// The panel School adds to the shared Settings screen.
///
/// Two questions no other THEYE product has an opinion about: what kind of
/// school this is, and what its grades are called. Both are here rather than
/// on a Settings tab of School's own, because a second settings screen sitting
/// next to the shared one and answering half the same questions is how a suite
/// stops feeling like one product.
class InstitutionSettings extends StatefulWidget {
  const InstitutionSettings({super.key});

  @override
  State<InstitutionSettings> createState() => _InstitutionSettingsState();
}

class _InstitutionSettingsState extends State<InstitutionSettings> {
  final _db = SchoolDatabase.instance;

  Institution? _school;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final school = await _db.institution();
    if (!mounted) return;
    setState(() => _school = school);
  }

  Future<void> _usePreset(String name) async {
    await _db.useBandPreset(name);
    final d = await _db.db;
    await PosCoreSchema.audit(
      d,
      operator: Session.instance.username,
      action: 'grade-scale-changed',
      details: name,
    );
    await _load();
    if (!mounted) return;
    setState(() => _message = 'Grading scale set to $name.');
  }

  Future<void> _editBand(GradeBand band) async {
    final controller = TextEditingController(
      text: band.minScore.round().toString(),
    );
    String? error;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => GlassDialog(
          title: 'Grade ${band.name}',
          icon: Icons.tune,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassInputField(
                controller: controller,
                labelText: 'Awarded from',
                hintText: 'Lowest score that still earns ${band.name}',
                keyboardType: TextInputType.number,
              ),
              if (error != null) ...[
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  error!,
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.accentOrange,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            GlassDialogButton(
              label: 'Save',
              primary: true,
              onPressed: () async {
                final value = double.tryParse(controller.text.trim());
                if (value == null) {
                  setDialogState(() => error = 'Enter a number.');
                  return;
                }
                try {
                  await _db.setBandMinimum(band.name, value);
                  if (context.mounted) Navigator.of(context).pop(true);
                } on ArgumentError catch (e) {
                  setDialogState(() => error = e.message.toString());
                }
              },
            ),
          ],
        ),
      ),
    );

    controller.dispose();
    if (ok == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final school = _school;
    if (school == null) return const SizedBox.shrink();

    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _section('This school'),
          const SizedBox(height: 4),
          _hint(
            'School Management is for primary schools. Report cards carry an '
            'aggregate over the best ${school.aggregateSubjects} subjects, '
            'and a division — which is how PLE still reports.',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          _hint(
            'A secondary school uses Secondary Management instead. It is a '
            'separate product because a secondary school runs O-level and '
            'A-level at the same time under two different assessment regimes '
            '— 20% school-based plus 80% UNEB with achievement levels at '
            'O-level, 100% examination with points at A-level — and neither '
            'of them has an aggregate or a division. A university uses '
            'Campus Management, for the same kind of reason.',
          ),

          const SizedBox(height: GlassLiquidTheme.spacingLarge),
          _section('Grading scale'),
          const SizedBox(height: 4),
          _hint(
            'These are rows you can edit, not something fixed in the software. '
            'UNEB has already replaced D1–F9 with A–E achievement '
            'levels once, and your older results are still on the old scale.',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          Wrap(
            spacing: GlassLiquidTheme.spacingSmall,
            runSpacing: GlassLiquidTheme.spacingSmall,
            children: [
              for (final name in SchoolDatabase.bandPresets.keys)
                GlassActionButton(
                  icon: Icons.list_alt,
                  label: name,
                  onPressed: () => _usePreset(name),
                ),
            ],
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          Wrap(
            spacing: GlassLiquidTheme.spacingSmall,
            runSpacing: GlassLiquidTheme.spacingSmall,
            children: [
              for (final band in school.bands)
                _BandChip(
                  band: band,
                  onTap: () => _editBand(band),
                ),
            ],
          ),

          if (_message != null) ...[
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
            _hint(_message!),
          ],
        ],
      ),
    );
  }

  Widget _section(String text) =>
      Text(text, style: GlassLiquidTheme.heading3);

  Widget _hint(String text) => Text(
    text,
    style: GlassLiquidTheme.caption.copyWith(
      height: 1.4,
      color: GlassLiquidTheme.textTertiary,
    ),
  );
}

/// One band, showing the score it is awarded from. Tapping edits the
/// threshold.
class _BandChip extends StatelessWidget {
  const _BandChip({required this.band, required this.onTap});

  final GradeBand band;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              band.name,
              style: GlassLiquidTheme.bodyMedium.copyWith(
                color: GlassLiquidTheme.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'from ${band.minScore.round()}',
              style: GlassLiquidTheme.caption.copyWith(
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

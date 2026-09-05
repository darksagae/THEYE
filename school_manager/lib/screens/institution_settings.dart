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
  List<Map<String, Object?>> _classes = const [];
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final school = await _db.institution();
    final classes = await _db.classes();
    if (!mounted) return;
    setState(() {
      _school = school;
      _classes = classes;
    });
  }

  /// One dialog for both jobs: [existing] null adds a class, present renames
  /// it. The two are the same form asking the same question, and a school
  /// naming its first class off this dialog should see exactly what renaming
  /// one looks like later.
  Future<void> _classDialog({Map<String, Object?>? existing}) async {
    final controller = TextEditingController(
      text: existing == null ? '' : existing['name'] as String,
    );
    String? error;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => GlassDialog(
          title: existing == null ? 'Add a class' : 'Rename ${existing['name']}',
          icon: Icons.class_outlined,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassInputField(
                controller: controller,
                labelText: 'Class name',
                hintText: 'P1, S1 East, Baby Class — whatever this school calls it',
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
              label: existing == null ? 'Add' : 'Save',
              primary: true,
              onPressed: () async {
                final name = controller.text;
                try {
                  final d = await _db.db;
                  if (existing == null) {
                    final id = await _db.addClass(
                      name,
                      sortOrder: _classes.length,
                    );
                    await PosCoreSchema.audit(
                      d,
                      operator: Session.instance.username,
                      action: 'class-added',
                      details: '${name.trim()} (#$id)',
                    );
                  } else {
                    await _db.renameClass(existing['id'] as int, name);
                    await PosCoreSchema.audit(
                      d,
                      operator: Session.instance.username,
                      action: 'class-renamed',
                      details: '${existing['name']} -> ${name.trim()}',
                    );
                  }
                  if (context.mounted) Navigator.of(context).pop(true);
                } on ArgumentError catch (e) {
                  setDialogState(() => error = e.message.toString());
                } catch (_) {
                  // The UNIQUE constraint on classes.name, surfacing as a raw
                  // DatabaseException rather than something worth a friendly
                  // message of its own -- a school renaming P4 to an existing
                  // P5 by mistake is the only way this fires.
                  setDialogState(
                    () => error = 'A class named "${name.trim()}" already exists.',
                  );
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

  Future<void> _deleteClass(Map<String, Object?> row) async {
    final id = row['id'] as int;
    final name = row['name'] as String;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Remove $name?',
        icon: Icons.delete_outline,
        content: Text(
          'This only works while the class is empty — it does not move or '
          'delete any pupil already in it.',
          style: GlassLiquidTheme.bodyMedium,
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          GlassDialogButton(
            label: 'Remove',
            primary: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (ok != true) return;

    try {
      await _db.deleteClass(id);
      final d = await _db.db;
      await PosCoreSchema.audit(
        d,
        operator: Session.instance.username,
        action: 'class-removed',
        details: name,
      );
      await _load();
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _message = e.message.toString());
    }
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
          _section('Classes'),
          const SizedBox(height: 4),
          _hint(
            'Every pupil belongs to one of these. There is nowhere else in the '
            'software to add one — this is it.',
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          Wrap(
            spacing: GlassLiquidTheme.spacingSmall,
            runSpacing: GlassLiquidTheme.spacingSmall,
            children: [
              for (final row in _classes)
                _ClassChip(
                  name: row['name'] as String,
                  onTap: () => _classDialog(existing: row),
                  onDelete: () => _deleteClass(row),
                ),
              GlassActionButton(
                icon: Icons.add,
                label: 'Add class',
                onPressed: () => _classDialog(),
              ),
            ],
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

/// One class. Tapping the name renames it; the small close button removes it
/// (refused while it still has pupils — see [SchoolDatabase.deleteClass]).
class _ClassChip extends StatelessWidget {
  const _ClassChip({
    required this.name,
    required this.onTap,
    required this.onDelete,
  });

  final String name;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.only(left: 14, right: 4, top: 4, bottom: 4),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
          border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              name,
              style: GlassLiquidTheme.bodyMedium.copyWith(
                color: GlassLiquidTheme.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 16),
              color: GlassLiquidTheme.textTertiary,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              tooltip: 'Remove $name',
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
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

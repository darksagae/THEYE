import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// Subjects, papers, assessment weights and grading scales — per level.
///
/// This screen is the product's answer to a curriculum that keeps moving. Every
/// number a national reform can change lives here as a row an operator edits:
/// how many papers a subject is examined in, what the coursework is worth, and
/// what a mark is called. None of it is in Dart.
///
/// The two facts it exists to absorb:
///
///  * The abridged A-level curriculum cut every subject to **two papers** for
///    the 2026 UACE. Biology went from three to two.
///  * A-level grading and a 20% coursework component arrive in **2028**. When
///    they do, this is two rows edited — not a release.
class CurriculumScreen extends StatefulWidget {
  const CurriculumScreen({super.key});

  @override
  State<CurriculumScreen> createState() => _CurriculumScreenState();
}

class _CurriculumScreenState extends State<CurriculumScreen> {
  final _db = SecondaryDatabase.instance;

  String _level = SecondaryDatabase.levelO;
  List<Map<String, Object?>> _subjects = const [];
  List<Map<String, Object?>> _combinations = const [];
  List<AssessmentComponent> _components = const [];
  List<Map<String, Object?>> _scales = const [];
  GradeScale? _scale;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final subjects = await _db.subjects(level: _level);
    final components = await _db.componentsFor(_level);
    final scales = await _db.gradeScales(level: _level);
    final scale = await _db.activeScale(_level);
    final combinations = _level == SecondaryDatabase.levelA
        ? await _db.combinations()
        : <Map<String, Object?>>[];
    if (!mounted) return;
    setState(() {
      _subjects = subjects;
      _components = components;
      _scales = scales;
      _scale = scale;
      _combinations = combinations;
      _loading = false;
    });
  }

  Future<void> _addSubject() async {
    final code = TextEditingController();
    final name = TextEditingController();
    var papers = _level == SecondaryDatabase.levelA ? 2 : 1;
    var compulsory = false;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Add a subject',
          icon: Icons.menu_book_outlined,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassInputField(
                controller: code,
                labelText: 'Code',
                hintText: _level == SecondaryDatabase.levelO ? '112' : 'P525',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(
                controller: name,
                labelText: 'Subject',
                hintText: 'Biology',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              _label('Examination papers'),
              const SizedBox(height: 4),
              _hint(
                'The abridged A-level curriculum cut every subject to two '
                'papers for the 2026 UACE. Biology used to be three.',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                children: [
                  for (var p = 1; p <= 4; p++)
                    SelectablePill(
                      label: p == 1 ? '1 paper' : '$p papers',
                      selected: p == papers,
                      onTap: () => setInner(() => papers = p),
                    ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: compulsory,
                title: Text('Compulsory', style: GlassLiquidTheme.bodyMedium),
                subtitle: Text(
                  'A missing compulsory subject is one of the reasons a UCE '
                  'candidate gets Result 2.',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.textTertiary,
                  ),
                ),
                onChanged: (v) => setInner(() => compulsory = v),
              ),
            ],
          ),
          actions: [
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            GlassDialogButton(
              label: 'Add',
              primary: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );

    final values = (code: code.text, name: name.text);
    code.dispose();
    name.dispose();
    if (ok != true) return;

    try {
      await _db.addSubject(
        code: values.code,
        name: values.name,
        level: _level,
        compulsory: compulsory,
        papers: papers,
      );
      await _load();
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  Future<void> _editPapers(Map<String, Object?> subject) async {
    var papers = subject['papers'] as int;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: (subject['name'] ?? '') as String,
          icon: Icons.description_outlined,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _label('Examination papers'),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                children: [
                  for (var p = 1; p <= 4; p++)
                    SelectablePill(
                      label: '$p',
                      selected: p == papers,
                      onTap: () => setInner(() => papers = p),
                    ),
                ],
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              _hint(
                'Marks already entered against a paper you remove are kept, '
                'not deleted. They are last year’s real results.',
              ),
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
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _db.setSubjectPapers(subject['id'] as int, papers);
    await _load();
  }

  Future<void> _editWeight(AssessmentComponent component) async {
    final controller = TextEditingController(
      text: component.weight.round().toString(),
    );
    String? error;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: component.name,
          icon: Icons.percent,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassInputField(
                controller: controller,
                labelText: 'Weight',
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
                  setInner(() => error = 'Enter a number.');
                  return;
                }
                try {
                  await _db.setComponentWeight(component.id, value);
                  if (context.mounted) Navigator.of(context).pop(true);
                } on ArgumentError catch (e) {
                  setInner(() => error = e.message.toString());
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

  Future<void> _addComponent() async {
    final name = TextEditingController(text: 'Continuous Assessment');
    final weight = TextEditingController(text: '20');
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Add a component',
        icon: Icons.add_chart,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GlassInputField(controller: name, labelText: 'Name'),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            GlassInputField(
              controller: weight,
              labelText: 'Weight',
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            _hint(
              'A-level gains a 20% coursework component in 2028. This is where '
              'it goes when it does — no new version needed.',
            ),
          ],
        ),
        actions: [
          GlassDialogButton(
            label: 'Cancel',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          GlassDialogButton(
            label: 'Add',
            primary: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    final values = (name: name.text, weight: double.tryParse(weight.text.trim()));
    name.dispose();
    weight.dispose();
    if (ok != true || values.weight == null) return;

    try {
      await _db.addComponent(
        level: _level,
        name: values.name,
        weight: values.weight!,
      );
      await _load();
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  Future<void> _editBand(SecondaryGradeBand band) async {
    final scale = _scale;
    if (scale == null) return;
    final controller = TextEditingController(
      text: band.minScore.round().toString(),
    );
    String? error;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Grade ${band.name}',
          icon: Icons.tune,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (band.descriptor.isNotEmpty) ...[
                _hint(band.descriptor),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
              ],
              GlassInputField(
                controller: controller,
                labelText: 'Awarded from',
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
                  setInner(() => error = 'Enter a number.');
                  return;
                }
                try {
                  await _db.setBandMinimum(scale.id, band.name, value);
                  if (context.mounted) Navigator.of(context).pop(true);
                } on ArgumentError catch (e) {
                  setInner(() => error = e.message.toString());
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

  Future<void> _addCombination() async {
    final code = TextEditingController();
    final name = TextEditingController();
    final chosen = <int>{};

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Add a combination',
          icon: Icons.dashboard_customize_outlined,
          width: 520,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GlassInputField(
                controller: code,
                labelText: 'Code',
                hintText: 'PCM',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(
                controller: name,
                labelText: 'Name',
                hintText: 'Physics, Chemistry, Mathematics',
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              _label('Principal subjects'),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final subject in _subjects)
                    SelectablePill(
                      label: (subject['name'] ?? '') as String,
                      selected: chosen.contains(subject['id'] as int),
                      onTap: () => setInner(() {
                        final id = subject['id'] as int;
                        if (!chosen.remove(id)) chosen.add(id);
                      }),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            GlassDialogButton(
              label: 'Add',
              primary: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );

    final values = (code: code.text, name: name.text);
    code.dispose();
    name.dispose();
    if (ok != true) return;

    try {
      final id = await _db.addCombination(values.code, name: values.name);
      for (final subjectId in chosen) {
        await _db.addCombinationSubject(
          combinationId: id,
          subjectId: subjectId,
        );
      }
      await _load();
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final isA = _level == SecondaryDatabase.levelA;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.school,
        title: 'Curriculum',
        pill: _loading ? null : '${_subjects.length} subjects',
        actions: [
          if (isA)
            GlassActionButton(
              icon: Icons.dashboard_customize_outlined,
              label: 'Add combination',
              onPressed: _addCombination,
            ),
          GlassActionButton(
            icon: Icons.add_chart,
            label: 'Add component',
            onPressed: _addComponent,
          ),
          GlassActionButton(
            icon: Icons.add,
            label: 'Add subject',
            onPressed: _addSubject,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              children: [
                Wrap(
                  spacing: 8,
                  children: [
                    SelectablePill(
                      label: 'O-level  ·  S1–S4',
                      selected: !isA,
                      onTap: () {
                        setState(() => _level = SecondaryDatabase.levelO);
                        _load();
                      },
                    ),
                    SelectablePill(
                      label: 'A-level  ·  S5–S6',
                      selected: isA,
                      accent: GlassLiquidTheme.accentPurple,
                      onTap: () {
                        setState(() => _level = SecondaryDatabase.levelA);
                        _load();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                _hint(
                  isA
                      ? 'Aligned curriculum since the S5 entrants of 2025; 2026 '
                            'is the first UACE under it. Two papers per subject, '
                            'no coursework yet, still the old points system. '
                            'Grading changes in 2028.'
                      : 'New Lower Secondary Curriculum since 2020. '
                            '20% school-based plus 80% UNEB, achievement '
                            'levels A–E, no aggregate and no division.',
                ),

                const SizedBox(height: GlassLiquidTheme.spacingLarge),
                Text('Assessment', style: GlassLiquidTheme.heading3),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                GlassDataTable(
                  columns: const ['Component', 'Weight', ''],
                  rows: [
                    for (final component in _components)
                      [
                        Text(component.name),
                        Text(
                          '${component.weight.round()}%',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        GlassActionButton(
                          icon: Icons.edit,
                          label: 'Edit',
                          onPressed: () => _editWeight(component),
                        ),
                      ],
                  ],
                ),
                const SizedBox(height: 6),
                _hint(
                  'Weights are re-normalised over whatever has been entered, so '
                  'a subject with no coursework yet reports the exam mark it '
                  'has — not 80% of it.',
                ),

                const SizedBox(height: GlassLiquidTheme.spacingLarge),
                Text('Subjects', style: GlassLiquidTheme.heading3),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                if (_subjects.isEmpty)
                  const GlassEmptyState(
                    icon: Icons.menu_book_outlined,
                    title: 'No subjects at this level yet',
                  )
                else
                  GlassDataTable(
                    columns: const [
                      'Code',
                      'Subject',
                      'Papers',
                      'Compulsory',
                      '',
                    ],
                    rows: [
                      for (final subject in _subjects)
                        [
                          Text((subject['code'] ?? '') as String),
                          Text((subject['name'] ?? '') as String),
                          Text(
                            '${subject['papers']}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          GlassChip(
                            label: subject['compulsory'] == 1
                                ? 'compulsory'
                                : 'elective',
                            color: subject['compulsory'] == 1
                                ? GlassLiquidTheme.accentBlue
                                : GlassLiquidTheme.textTertiary,
                          ),
                          GlassActionButton(
                            icon: Icons.description_outlined,
                            label: 'Papers',
                            onPressed: () => _editPapers(subject),
                          ),
                        ],
                    ],
                  ),

                if (isA) ...[
                  const SizedBox(height: GlassLiquidTheme.spacingLarge),
                  Text('Combinations', style: GlassLiquidTheme.heading3),
                  const SizedBox(height: GlassLiquidTheme.spacingSmall),
                  if (_combinations.isEmpty)
                    const GlassEmptyState(
                      icon: Icons.dashboard_customize_outlined,
                      title: 'No combinations yet',
                      subtitle:
                          'PCM, PCB, HEG — a set a student takes in one go.',
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final combination in _combinations)
                          GlassChip(
                            label:
                                '${combination['code']}  ·  '
                                '${combination['subject_count']} subjects',
                            color: GlassLiquidTheme.accentPurple,
                          ),
                      ],
                    ),
                ],

                const SizedBox(height: GlassLiquidTheme.spacingLarge),
                Text('Grading', style: GlassLiquidTheme.heading3),
                const SizedBox(height: 4),
                _hint(
                  isA
                      ? 'Principal subjects still carry points — A is 6 down '
                            'to F at 0, with O worth 1 as a subsidiary pass. '
                            'Correct for 2026 and until the 2028 reform.'
                      : 'These thresholds are your school’s, not '
                            'UNEB’s. UNEB publishes no fixed percentage '
                            'boundaries for A–E; grades come from a '
                            'standard-setting process each year.',
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final scale in _scales)
                      GlassChip(
                        label:
                            '${scale['name']}'
                            '${scale['active'] == 1 ? '  ·  in use' : ''}',
                        color: scale['active'] == 1
                            ? GlassLiquidTheme.success
                            : GlassLiquidTheme.textTertiary,
                      ),
                  ],
                ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                if (_scale != null)
                  GlassDataTable(
                    columns: const ['Grade', 'From', 'Points', 'Means', ''],
                    rows: [
                      for (final band in _scale!.bands)
                        [
                          Text(
                            band.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text('${band.minScore.round()}'),
                          Text(
                            band.points == 0
                                ? '—'
                                : band.points.round().toString(),
                          ),
                          Text(
                            band.descriptor.isEmpty ? '—' : band.descriptor,
                            style: TextStyle(color: GlassLiquidTheme.textSecondary),
                          ),
                          GlassActionButton(
                            icon: Icons.edit,
                            label: 'Edit',
                            onPressed: () => _editBand(band),
                          ),
                        ],
                    ],
                  ),
              ],
            ),
    );
  }

  Widget _label(String text) => Text(
    text,
    style: GlassLiquidTheme.bodyMedium.copyWith(color: GlassLiquidTheme.textPrimary),
  );

  Widget _hint(String text) => Text(
    text,
    style: GlassLiquidTheme.caption.copyWith(
      height: 1.4,
      color: GlassLiquidTheme.textTertiary,
    ),
  );
}

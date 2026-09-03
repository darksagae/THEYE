import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/campus_manager_database.dart';
import 'package:theye_ui/theme.dart';

/// The university's own regulations, as rows.
///
/// Every number on this screen came out of Makerere's *Guidelines: Operations
/// of the Semester/Credit Unit System*, which most Ugandan universities track
/// closely — and "closely" is not "exactly", which is the whole reason they
/// are editable rather than compiled in. A university whose coursework is 30%
/// and another whose coursework is 40% are both obeying the same rule.
///
/// The screen states each rule beside the field, because a registrar changing
/// a number here is doing something consequential and should be able to see
/// what the regulation actually says without leaving the software.
class RegulationsScreen extends StatefulWidget {
  const RegulationsScreen({super.key});

  @override
  State<RegulationsScreen> createState() => _RegulationsScreenState();
}

class _RegulationsScreenState extends State<RegulationsScreen> {
  final _db = CampusDatabase.instance;

  CampusPolicy? _policy;
  List<AssessmentComponent> _components = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final policy = await _db.policy();
    final components = await _db.components();
    if (!mounted) return;
    setState(() {
      _policy = policy;
      _components = components;
      _loading = false;
    });
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // ------------------------------------------------------- assessment split

  Future<void> _editWeights() async {
    final controllers = {
      for (final component in _components)
        component.id: TextEditingController(
          text: _trim(component.weight),
        ),
    };
    String? error;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Assessment split',
          icon: Icons.percent,
          width: 460,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Coursework is not less than 30% nor more than 40% of a '
                "course's marks, and the university examination is a maximum "
                'of 70%. The three must add to 100.',
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              for (final component in _components) ...[
                GlassInputField(
                  controller: controllers[component.id]!,
                  labelText:
                      '${component.name}  ·  '
                      '${component.isCoursework ? 'coursework' : 'examination'}',
                  keyboardType: TextInputType.number,
                ),
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
              ],
              if (error != null) ...[
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  error!,
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.accentOrange,
                    height: 1.4,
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
                final updated = <AssessmentComponent>[];
                for (final component in _components) {
                  final value = double.tryParse(
                    controllers[component.id]!.text.trim(),
                  );
                  if (value == null) {
                    setInner(() => error = '${component.name} is not a number');
                    return;
                  }
                  updated.add(component.copyWith(weight: value));
                }
                try {
                  await _db.setComponents(updated);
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

    for (final controller in controllers.values) {
      controller.dispose();
    }
    if (saved == true) {
      _say('Totals already recorded have been recomputed.');
      await _load();
    }
  }

  // --------------------------------------------------------- simple numbers

  Future<void> _editNumber({
    required String title,
    required String rule,
    required String label,
    required String initial,
    required Future<void> Function(String value) save,
  }) async {
    final controller = TextEditingController(text: initial);
    String? error;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: title,
          icon: Icons.rule,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                rule,
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              GlassInputField(
                controller: controller,
                labelText: label,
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
                try {
                  await save(controller.text.trim());
                  if (context.mounted) Navigator.of(context).pop(true);
                } on ArgumentError catch (e) {
                  setInner(() => error = e.message.toString());
                } on FormatException {
                  setInner(() => error = 'That is not a number');
                }
              },
            ),
          ],
        ),
      ),
    );

    controller.dispose();
    if (saved == true) await _load();
  }

  static String _trim(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final policy = _policy;

    return GlassScreen(
      header: const GlassHeader(
        icon: Icons.gavel,
        title: 'Regulations',
        pill: 'Every number here is a row',
      ),
      child: _loading || policy == null
          ? const Center(child: CircularProgressIndicator())
          : SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _assessment(policy),
                  const SizedBox(height: GlassLiquidTheme.spacingLarge),
                  _load_(policy),
                  const SizedBox(height: GlassLiquidTheme.spacingLarge),
                  _retakes(policy),
                  const SizedBox(height: GlassLiquidTheme.spacingLarge),
                  _scale(policy),
                ],
              ),
            ),
    );
  }

  Widget _assessment(CampusPolicy policy) {
    final coursework = _components
        .where((c) => c.isCoursework)
        .fold<double>(0, (sum, c) => sum + c.weight);
    final exam = _components
        .where((c) => !c.isCoursework)
        .fold<double>(0, (sum, c) => sum + c.weight);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(
          'Assessment',
          'Coursework ${_trim(policy.minCoursework)}–'
              '${_trim(policy.maxCoursework)}%, examination at most '
              '${_trim(policy.maxExam)}%. Coursework must be at least one '
              'test and one take-home assignment, or two tests.',
          onEdit: _editWeights,
        ),
        GlassPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final component in _components)
                _row(
                  component.name,
                  '${_trim(component.weight)}%',
                  note: component.isCoursework ? 'coursework' : 'examination',
                ),
              Divider(color: GlassLiquidTheme.borderSubtle, height: 20),
              _row(
                'Coursework total',
                '${_trim(coursework)}%',
                emphasis:
                    coursework < policy.minCoursework ||
                    coursework > policy.maxCoursework,
              ),
              _row(
                'Examination total',
                '${_trim(exam)}%',
                emphasis: exam > policy.maxExam,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _load_(CampusPolicy policy) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _heading(
        'Semester load',
        'A credit unit is one contact hour a week for a semester, or fifteen '
            'contact hours. The ceiling sits above the normal maximum on '
            'purpose: the headroom is what a student carries retakes in.',
        onEdit: () => _editNumber(
          title: 'Maximum semester load',
          rule:
              'The most credit units a student may register in one semester, '
              'retakes included.',
          label: 'Credit units',
          initial: '${policy.maxLoad}',
          save: (value) =>
              _db.setLoadPolicy(maxLoad: int.parse(value)),
        ),
      ),
      GlassPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row(
              'Normal load',
              '${policy.normalLoadMin}–${policy.normalLoadMax} CU',
            ),
            _row('Maximum load', '${policy.maxLoad} CU'),
            _row('Pass mark', '${_trim(policy.passMark)}%'),
          ],
        ),
      ),
    ],
  );

  Widget _retakes(CampusPolicy policy) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _heading(
        'Retakes and progression',
        'A student retakes a course when it is next offered until they reach '
            'the pass mark. The second failure of the same course is a '
            'warning; the third discontinues. A CGPA below the threshold is '
            'probationary progress, and consecutive probations discontinue.',
        onEdit: () => _editNumber(
          title: 'Retakes at a time',
          rule:
              '"A student shall not be allowed to accumulate more than five '
              'retake Courses at a time." Past this the student stays back '
              'and clears the backlog over more than one semester.',
          label: 'Retakes per semester',
          initial: '${policy.maxRetakes}',
          save: (value) => _db.setRetakePolicy(maxRetakes: int.parse(value)),
        ),
      ),
      GlassPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row('Retakes at a time', '${policy.maxRetakes}'),
            _row(
              'Probation below',
              'CGPA ${policy.probationCgpa.toStringAsFixed(1)}',
            ),
            _row(
              'Discontinued after',
              '${policy.failuresToDiscontinue} failures of one course',
            ),
            _row(
              'Or after',
              '${policy.maxConsecutiveProbations} consecutive probations',
            ),
            _row(
              'Retake counts',
              policy.retakeRule == CampusDatabase.retakeLast
                  ? 'the last attempt'
                  : 'the better attempt',
              note: 'listed for every attempt, counted once',
            ),
          ],
        ),
      ),
    ],
  );

  Widget _scale(CampusPolicy policy) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _heading(
        'Grading scale',
        'Grade points, not letters: the letter is the label and the points '
            'are what a GPA is made of. A+ and A are both worth 5.0 — the '
            'scale tops out, and only the letter separates 95 from 85.',
      ),
      GlassPanel(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            for (final band in policy.bands)
              InkWell(
                onTap: () => _editNumber(
                  title: 'Grade ${band.name}',
                  rule:
                      'The lowest mark that earns this grade. Credits are '
                      'earned at the pass mark and above.',
                  label: 'From',
                  initial: _trim(band.minScore),
                  save: (value) =>
                      _db.setBandMinimum(band.name, double.parse(value)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 48,
                        child: Text(
                          band.name,
                          style: GlassLiquidTheme.bodyMedium.copyWith(
                            color: GlassLiquidTheme.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: Text(
                          'from ${_trim(band.minScore)}',
                          style: GlassLiquidTheme.caption.copyWith(
                            color: GlassLiquidTheme.textTertiary,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 70,
                        child: Text(
                          band.points.toStringAsFixed(1),
                          style: GlassLiquidTheme.bodyMedium.copyWith(
                            color: GlassLiquidTheme.accentBlue,
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          band.interpretation,
                          style: GlassLiquidTheme.caption.copyWith(
                            color: GlassLiquidTheme.textTertiary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _heading(String title, String blurb, {VoidCallback? onEdit}) => Padding(
    padding: const EdgeInsets.only(bottom: GlassLiquidTheme.spacingMedium),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GlassLiquidTheme.bodyMedium.copyWith(
                  color: GlassLiquidTheme.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                blurb,
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
        if (onEdit != null) ...[
          const SizedBox(width: GlassLiquidTheme.spacingMedium),
          GlassActionButton(icon: Icons.edit, label: 'Edit', onPressed: onEdit),
        ],
      ],
    ),
  );

  Widget _row(
    String label,
    String value, {
    String note = '',
    bool emphasis = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: GlassLiquidTheme.bodyMedium.copyWith(
              color: GlassLiquidTheme.textSecondary,
            ),
          ),
        ),
        if (note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Text(
              note,
              style: GlassLiquidTheme.caption.copyWith(
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
          ),
        Text(
          value,
          style: GlassLiquidTheme.bodyMedium.copyWith(
            color: emphasis ? GlassLiquidTheme.accentOrange : GlassLiquidTheme.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

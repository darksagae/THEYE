import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import '../services/result_slip_pdf.dart';
import 'widgets.dart';

/// A student's results for a term, and the printable slip.
///
/// Two levels, two documents, and the screen reads differently for each — an
/// O-level slip is about competence and qualification, an A-level one is about
/// points. Neither shows an aggregate or a division; both were removed.
class ResultsScreen extends StatefulWidget {
  const ResultsScreen({super.key});

  @override
  State<ResultsScreen> createState() => _ResultsScreenState();
}

class _ResultsScreenState extends State<ResultsScreen> {
  final _db = SecondaryDatabase.instance;
  final _score = NumberFormat('#,##0.0');

  List<Map<String, Object?>> _students = const [];
  List<Map<String, Object?>> _terms = const [];
  ResultSlip? _slip;
  int? _studentId;
  int? _termId;
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final students = await _db.students(query: _query);
    final terms = await _db.terms();
    _termId ??= (await _db.currentTerm())?['id'] as int?;
    final slip = (_studentId == null || _termId == null)
        ? null
        : await _db.resultSlipFor(studentId: _studentId!, termId: _termId!);
    if (!mounted) return;
    setState(() {
      _students = students;
      _terms = terms;
      _slip = slip;
      _loading = false;
    });
  }

  Future<void> _savePdf() async {
    final slip = _slip;
    if (slip == null) return;
    final path = await ResultSlipPdf.save(slip);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Saved to $path')));
  }

  Future<void> _recordProject() async {
    if (_studentId == null || _termId == null) return;
    final title = TextEditingController(text: _slip?.projectWorkTitle ?? '');
    final score = TextEditingController(
      text: _slip?.projectWorkScore?.round().toString() ?? '',
    );
    String? error;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Project Work',
          icon: Icons.science_outlined,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Mandatory at O-level, and reported on its own rather than '
                'inside a subject. A candidate with no Project Work score does '
                'not qualify for the certificate at all.',
                style: GlassLiquidTheme.caption.copyWith(
                  height: 1.4,
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              GlassInputField(controller: title, labelText: 'Title'),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              GlassInputField(
                controller: score,
                labelText: 'Score out of 100',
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
              onPressed: () {
                final value = double.tryParse(score.text.trim());
                if (value == null || value < 0 || value > 100) {
                  setInner(() => error = 'Enter a score between 0 and 100');
                  return;
                }
                Navigator.of(context).pop(true);
              },
            ),
          ],
        ),
      ),
    );

    final values = (
      title: title.text,
      score: double.tryParse(score.text.trim()),
    );
    title.dispose();
    score.dispose();
    if (ok != true || values.score == null) return;

    await _db.saveProjectWork(
      studentId: _studentId!,
      termId: _termId!,
      score: values.score!,
      title: values.title,
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final slip = _slip;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.description,
        title: 'Results',
        pill: slip == null
            ? null
            : slip.isALevel
            ? '${slip.uacePoints} points'
            : slip.resultCode,
        actions: [
          if (slip != null && slip.isOLevel)
            GlassActionButton(
              icon: Icons.science_outlined,
              label: 'Project Work',
              onPressed: _recordProject,
            ),
          if (slip != null)
            GlassActionButton(
              icon: Icons.picture_as_pdf,
              label: 'Save PDF',
              onPressed: _savePdf,
            ),
        ],
      ),
      search: GlassSearchBar(
        hintText: 'Search students',
        onChanged: (q) {
          _query = q;
          _load();
        },
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_terms.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in _terms)
                        SelectablePill(
                          label: (t['name'] ?? '') as String,
                          selected: t['id'] == _termId,
                          onTap: () {
                            setState(() => _termId = t['id'] as int);
                            _load();
                          },
                        ),
                    ],
                  ),
                const SizedBox(height: GlassLiquidTheme.spacingMedium),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 2, child: _studentList()),
                      const SizedBox(width: GlassLiquidTheme.spacingMedium),
                      Expanded(flex: 4, child: _body(slip)),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _studentList() {
    if (_students.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.people_outline,
        title: 'No students',
      );
    }
    return ListView.builder(
      itemCount: _students.length,
      itemBuilder: (context, i) {
        final s = _students[i];
        return GlassListCard(
          title: (s['name'] ?? '') as String,
          subtitle:
              '${s['admission_no']}  ·  ${s['class_name'] ?? 'no class'}',
          leading: PersonPhoto(
            name: (s['name'] ?? '') as String,
            photoPath: s['photo_path'] as String?,
            size: 34,
          ),
          onTap: () {
            setState(() => _studentId = s['id'] as int);
            _load();
          },
        );
      },
    );
  }

  Widget _body(ResultSlip? slip) {
    if (_studentId == null) {
      return const GlassEmptyState(
        icon: Icons.touch_app_outlined,
        title: 'Pick a student',
      );
    }
    if (slip == null) {
      return const GlassEmptyState(
        icon: Icons.description_outlined,
        title: 'No marks this term',
        subtitle: 'Enter marks first — a partial term is not a result.',
      );
    }

    return ListView(
      children: [
        GlassPanel(
          child: Row(
            children: [
              PersonPhoto(
                name: slip.studentName,
                photoPath: slip.photoPath,
                size: 52,
              ),
              const SizedBox(width: GlassLiquidTheme.spacingMedium),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(slip.studentName, style: GlassLiquidTheme.heading3),
                    const SizedBox(height: 4),
                    Text(
                      '${slip.admissionNo}  ·  ${slip.className}  ·  '
                      '${slip.termName}',
                      style: GlassLiquidTheme.caption.copyWith(
                        color: GlassLiquidTheme.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              GlassChip(
                label: slip.isALevel ? 'A-level' : 'O-level',
                color: slip.isALevel
                    ? GlassLiquidTheme.accentPurple
                    : GlassLiquidTheme.accentBlue,
              ),
            ],
          ),
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        if (slip.isOLevel) _resultBanner(slip),
        if (slip.isOLevel)
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
        GlassDataTable(
          // Six columns at A-level, and the last of them is the points total
          // the whole slip is read for. Tighter spacing keeps it on screen.
          columnSpacing: slip.isALevel ? 28 : 56,
          columns: slip.isALevel
              ? const ['Subject', 'Role', 'Papers', 'Mark', 'Grade', 'Points']
              : const ['Subject', 'Mark', 'Grade', 'Means'],
          rows: [
            for (final line in slip.lines)
              if (slip.isALevel)
                [
                  Text(line.subject),
                  Text(
                    line.role,
                    style: TextStyle(
                      color: line.role == SecondaryDatabase.roleSubsidiary
                          ? GlassLiquidTheme.accentOrange
                          : Colors.white70,
                    ),
                  ),
                  Text(
                    '${line.papersMarked}/${line.papersExpected}',
                    style: TextStyle(
                      color: line.papersMarked < line.papersExpected
                          ? GlassLiquidTheme.accentOrange
                          : Colors.white70,
                    ),
                  ),
                  Text(_score.format(line.mark)),
                  Text(
                    line.grade,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(line.points.round().toString()),
                ]
              else
                [
                  Text(line.subject),
                  Text(_score.format(line.mark)),
                  Text(
                    line.grade,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    _descriptor(line.grade),
                    style: const TextStyle(color: Colors.white70),
                  ),
                ],
          ],
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        GlassPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (slip.isOLevel) ...[
                _line(
                  'Subjects',
                  '${slip.lines.length} of ${slip.minSubjects} required',
                ),
                _line(
                  'Project Work',
                  slip.projectWorkScore == null
                      ? 'Not submitted'
                      : _score.format(slip.projectWorkScore),
                  warn: slip.projectWorkScore == null,
                ),
                _line('Average', _score.format(slip.average)),
              ] else ...[
                _line('Principal passes', '${slip.principalPasses}'),
                _line(
                  'Total points',
                  '${slip.uacePoints}',
                  strong: true,
                ),
              ],
              if (slip.incompleteSubjects.isNotEmpty) ...[
                const SizedBox(height: GlassLiquidTheme.spacingSmall),
                Text(
                  'Papers still unmarked: '
                  '${slip.incompleteSubjects.join('; ')}',
                  style: GlassLiquidTheme.caption.copyWith(
                    color: GlassLiquidTheme.accentOrange,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// Result 1 or Result 2, and **why**. A verdict without a reason is not
  /// something a head teacher can act on.
  Widget _resultBanner(ResultSlip slip) {
    final qualified = slip.failedRules.isEmpty;
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                qualified ? Icons.verified_outlined : Icons.error_outline,
                size: 20,
                color: qualified
                    ? GlassLiquidTheme.success
                    : GlassLiquidTheme.accentOrange,
              ),
              const SizedBox(width: GlassLiquidTheme.spacingSmall),
              Text(
                '${slip.resultCode}  ·  ${slip.resultMeaning}',
                style: GlassLiquidTheme.bodyLarge.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          if (qualified)
            Text(
              'Result 1 means qualified for the certificate. It is not a '
              'division and not a first grade — a misreading common enough to '
              'be worth saying.',
              style: GlassLiquidTheme.caption.copyWith(
                height: 1.4,
                color: GlassLiquidTheme.textTertiary,
              ),
            )
          else
            for (final reason in slip.failedRules)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '· $reason',
                  style: GlassLiquidTheme.bodyMedium.copyWith(
                    color: GlassLiquidTheme.accentOrange,
                  ),
                ),
              ),
        ],
      ),
    );
  }

  static String _descriptor(String grade) => switch (grade) {
    'A' => 'Exceptional',
    'B' => 'Outstanding',
    'C' => 'Satisfactory',
    'D' => 'Basic',
    'E' => 'Elementary',
    _ => '—',
  };

  Widget _line(
    String label,
    String value, {
    bool warn = false,
    bool strong = false,
  }) {
    final style = GlassLiquidTheme.bodyMedium.copyWith(
      color: warn ? GlassLiquidTheme.accentOrange : Colors.white,
      fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
      fontSize: strong ? 15 : 13,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [Text(label, style: style), Text(value, style: style)],
      ),
    );
  }
}

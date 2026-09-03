import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/campus_manager_database.dart';
import '../services/transcript_pdf.dart';
import 'package:theye_ui/theme.dart';

/// A student's whole academic record, on screen and as a PDF.
///
/// The document a university issues, and the reason this product exists apart
/// from School: it spans every semester rather than one term, and its number
/// is a credit-weighted CGPA rather than an average of scores.
class TranscriptsScreen extends StatefulWidget {
  const TranscriptsScreen({super.key});

  @override
  State<TranscriptsScreen> createState() => _TranscriptsScreenState();
}

class _TranscriptsScreenState extends State<TranscriptsScreen> {
  final _db = CampusDatabase.instance;
  final _gpa = NumberFormat('0.00');
  final _score = NumberFormat('#,##0.0');

  List<Map<String, Object?>> _students = const [];
  Transcript? _transcript;
  int? _studentId;
  String _query = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final students = await _db.students(query: _query);
    final transcript = _studentId == null
        ? null
        : await _db.transcriptFor(_studentId!);
    if (!mounted) return;
    setState(() {
      _students = students;
      _transcript = transcript;
      _loading = false;
    });
  }

  Future<void> _savePdf() async {
    final transcript = _transcript;
    if (transcript == null) return;
    final path = await TranscriptPdf.save(transcript);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Saved to $path')));
  }

  @override
  Widget build(BuildContext context) {
    final transcript = _transcript;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.description,
        title: 'Transcripts',
        pill: transcript == null
            ? null
            : 'CGPA ${_gpa.format(transcript.cgpa)}',
        actions: [
          if (transcript != null)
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
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: _studentList()),
                const SizedBox(width: GlassLiquidTheme.spacingMedium),
                Expanded(flex: 4, child: _body(transcript)),
              ],
            ),
    );
  }

  Widget _studentList() {
    if (_students.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.school_outlined,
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
              '${s['registration_no']}  ·  '
              '${s['programme_code'] ?? 'no programme'}',
          onTap: () {
            setState(() => _studentId = s['id'] as int);
            _load();
          },
        );
      },
    );
  }

  Widget _body(Transcript? transcript) {
    if (_studentId == null) {
      return const GlassEmptyState(
        icon: Icons.touch_app_outlined,
        title: 'Pick a student',
      );
    }
    if (transcript == null || transcript.semesters.isEmpty) {
      return const GlassEmptyState(
        icon: Icons.description_outlined,
        title: 'Nothing to transcribe yet',
        subtitle: 'Enrol them on courses and enter results first.',
      );
    }

    return ListView(
      children: [
        GlassPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(transcript.studentName, style: GlassLiquidTheme.heading3),
              const SizedBox(height: 4),
              Text(
                [
                  transcript.registrationNo,
                  if (transcript.programme.isNotEmpty) transcript.programme,
                  if (transcript.faculty.isNotEmpty) transcript.faculty,
                ].join('  ·  '),
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              Wrap(
                spacing: GlassLiquidTheme.spacingMedium,
                runSpacing: GlassLiquidTheme.spacingSmall,
                children: [
                  _stat('CGPA', _gpa.format(transcript.cgpa)),
                  _stat('Credits earned', '${transcript.creditsEarned}'),
                  // Higher degrees are not classified, and the line says so
                  // rather than showing a blank that reads as missing data.
                  _stat(
                    transcript.isClassified ? 'Classification' : 'Award',
                    transcript.classificationLine,
                  ),
                ],
              ),
            ],
          ),
        ),
        for (final semester in transcript.semesters.keys) ...[
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(semester, style: GlassLiquidTheme.heading3),
              Text(
                'GPA ${_gpa.format(transcript.gpaFor(semester))}',
                style: GlassLiquidTheme.bodyMedium.copyWith(
                  color: GlassLiquidTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          GlassDataTable(
            // Six columns, and the last is the grade points the GPA is
            // actually made of. Material's default spacing pushes it off the
            // right edge.
            columnSpacing: 28,
            columns: const ['Code', 'Course', 'CU', 'Score', 'Grade', 'Points'],
            rows: [
              for (final line in transcript.semesters[semester]!)
                [
                  Text(line.code),
                  Text(
                    line.attempt > 1
                        ? '${line.name}  (retake ${line.attempt})'
                        : line.name,
                    style: TextStyle(
                      color: line.attempt > 1
                          ? GlassLiquidTheme.accentOrange
                          : GlassLiquidTheme.textPrimary,
                    ),
                  ),
                  Text('${line.creditUnits}'),
                  Text(line.score == null ? '—' : _score.format(line.score)),
                  Text(line.grade.isEmpty ? '—' : line.grade),
                  Text(
                    line.points == null ? '—' : _gpa.format(line.points),
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _stat(String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        label,
        style: GlassLiquidTheme.caption.copyWith(
          color: GlassLiquidTheme.textTertiary,
        ),
      ),
      Text(
        value,
        style: GlassLiquidTheme.heading3.copyWith(fontSize: 18),
      ),
    ],
  );
}

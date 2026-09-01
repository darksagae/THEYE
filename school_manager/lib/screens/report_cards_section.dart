import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';
import '../services/report_card_pdf.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// Report cards: one, a class, or the whole school — and a look at the paper
/// before any of it is printed.
///
/// The old screen had a button on every row of the gradebook, so a school of
/// four hundred generated four hundred cards by clicking four hundred buttons
/// on the last afternoon of term. The batch is the whole point of the feature.
///
/// The preview is the other half. A card is the one thing here that leaves the
/// building, and the first time anybody sees what it looks like should not be
/// after four hundred of them have been printed.
class ReportCardsSection extends StatefulWidget {
  const ReportCardsSection({
    super.key,
    required this.classId,
    required this.term,
    required this.className,
  });

  final int classId;
  final String term;
  final String className;

  @override
  State<ReportCardsSection> createState() => _ReportCardsSectionState();
}

class _ReportCardsSectionState extends State<ReportCardsSection> {
  final _db = SchoolDatabase.instance;

  List<Map<String, Object?>> _students = const [];
  ReportCard? _preview;
  int? _studentId;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final students = await _db.students(classId: widget.classId);
    _studentId ??= students.isEmpty ? null : students.first['id'] as int;
    if (_studentId != null && !students.any((s) => s['id'] == _studentId)) {
      _studentId = students.isEmpty ? null : students.first['id'] as int;
    }
    final preview = _studentId == null
        ? null
        : await _db.reportCardFor(_studentId!, widget.term);
    if (!mounted) return;
    setState(() {
      _students = students;
      _preview = preview;
      _loading = false;
    });
  }

  Future<void> _single() async {
    final card = _preview;
    if (card == null) {
      _say('No marks for this pupil in ${widget.term}.');
      return;
    }
    final path = await ReportCardPdf.save(card);
    _say('Saved to $path');
  }

  Future<void> _bulk({required bool wholeSchool}) async {
    setState(() => _busy = true);
    final cards = wholeSchool
        ? await _db.reportCardsForSchool(widget.term)
        : await _db.reportCardsForClass(widget.classId, widget.term);

    if (cards.isEmpty) {
      if (!mounted) return;
      setState(() => _busy = false);
      _say('No marks for ${widget.term} — nothing to print.');
      return;
    }

    // How many were passed over. A batch that quietly produces twenty-six
    // cards for a class of thirty does it on the morning they are handed out.
    final roll = wholeSchool
        ? (await _db.students()).length
        : _students.length;
    final skipped = roll - cards.length;

    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => GlassDialog(
        title: 'Generate ${cards.length} report cards',
        icon: Icons.picture_as_pdf,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'One PDF per pupil for '
              '${wholeSchool ? 'the whole school' : widget.className}, '
              '${widget.term}, saved to the reports folder.',
              style: GlassLiquidTheme.bodyMedium.copyWith(color: GlassLiquidTheme.textPrimary),
            ),
            if (skipped > 0) ...[
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Text(
                skipped == 1
                    ? '1 pupil has no marks this term and will be skipped.'
                    : '$skipped pupils have no marks this term and will be '
                          'skipped.',
                style: GlassLiquidTheme.caption.copyWith(
                  height: 1.4,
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
            label: 'Generate',
            primary: true,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (ok != true) {
      if (mounted) setState(() => _busy = false);
      return;
    }

    String? directory;
    for (final card in cards) {
      final path = await ReportCardPdf.save(card);
      directory ??= path.substring(0, path.lastIndexOf(RegExp(r'[/\\]')));
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _say(
      '${cards.length} report cards saved to $directory'
      '${skipped == 0 ? '' : '  ·  $skipped skipped for having no marks'}',
    );
  }

  void _say(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());

    return ListView(
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth > 760;
            final width = wide
                ? (constraints.maxWidth - 2 * GlassLiquidTheme.spacingMedium) / 3
                : constraints.maxWidth;
            return Wrap(
              spacing: GlassLiquidTheme.spacingMedium,
              runSpacing: GlassLiquidTheme.spacingMedium,
              children: [
                SizedBox(
                  width: width,
                  child: _Generator(
                    title: 'Single report card',
                    subtitle: 'The pupil below',
                    icon: Icons.description_outlined,
                    highlighted: true,
                    enabled: !_busy && _preview != null,
                    onTap: _single,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: _Generator(
                    title: 'Bulk generate (class)',
                    subtitle: widget.className.isEmpty
                        ? 'Everyone in this class'
                        : 'Everyone in ${widget.className}',
                    icon: Icons.folder_copy_outlined,
                    enabled: !_busy,
                    onTap: () => _bulk(wholeSchool: false),
                  ),
                ),
                SizedBox(
                  width: width,
                  child: _Generator(
                    title: 'Bulk generate (school)',
                    subtitle: 'Every class, one batch',
                    icon: Icons.apartment_outlined,
                    enabled: !_busy,
                    onTap: () => _bulk(wholeSchool: true),
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: GlassLiquidTheme.spacingLarge),
        Row(
          children: [
            Text('Preview', style: GlassLiquidTheme.heading3),
            const SizedBox(width: GlassLiquidTheme.spacingMedium),
            if (_students.isNotEmpty)
              Expanded(
                child: GlassSelect<int>(
                  label: '',
                  value: _studentId ?? -1,
                  width: 280,
                  options: [
                    for (final s in _students)
                      (s['id'] as int, (s['name'] ?? '') as String),
                  ],
                  onChanged: (id) {
                    setState(() {
                      _studentId = id;
                      _loading = true;
                    });
                    _load();
                  },
                ),
              ),
          ],
        ),
        const SizedBox(height: GlassLiquidTheme.spacingMedium),
        if (_preview case final card?)
          _Paper(card: card)
        else
          const GlassEmptyState(
            icon: Icons.description_outlined,
            title: 'No marks for this pupil this term',
            subtitle: 'A term with nothing in it is not a result.',
          ),
      ],
    );
  }
}

class _Generator extends StatelessWidget {
  const _Generator({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.enabled,
    required this.onTap,
    this.highlighted = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final accent = GlassLiquidTheme.accentGreen;
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: highlighted
                ? accent.withValues(alpha: 0.12)
                : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(GlassLiquidTheme.radiusMedium),
            border: Border.all(
              color: highlighted
                  ? accent.withValues(alpha: 0.5)
                  : Colors.white.withValues(alpha: 0.16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: highlighted ? accent : GlassLiquidTheme.textSecondary),
              const SizedBox(height: GlassLiquidTheme.spacingSmall),
              Text(
                title,
                style: GlassLiquidTheme.bodyLarge.copyWith(
                  color: GlassLiquidTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GlassLiquidTheme.caption.copyWith(
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The card as it will print: black on white, on paper.
///
/// Deliberately not glass. This is the one artefact in the product that leaves
/// the building, and a preview styled like the app would tell a head teacher
/// nothing about what a parent is going to be holding. The numbers come from
/// the same [ReportCard] the PDF is built from, so the two cannot disagree.
class _Paper extends StatelessWidget {
  const _Paper({required this.card});

  final ReportCard card;

  @override
  Widget build(BuildContext context) {
    final profile = PosConfig.instance.profile;
    final money = NumberFormat('#,##0.#');
    const ink = Color(0xFF1A1A1A);
    const faint = Color(0xFF6B6B6B);

    return Center(
      child: Container(
        width: 620,
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: const Color(0xFFFDFCF7),
          borderRadius: BorderRadius.circular(6),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: DefaultTextStyle(
          style: const TextStyle(color: ink, fontSize: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Text(
                  profile.companyName.isEmpty
                      ? 'Report card'
                      : profile.companyName.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: ink,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              if (profile.address.trim().isNotEmpty ||
                  profile.phonePrimary.trim().isNotEmpty) ...[
                const SizedBox(height: 4),
                Center(
                  child: Text(
                    [
                      if (profile.address.trim().isNotEmpty) profile.address,
                      if (profile.phonePrimary.trim().isNotEmpty)
                        profile.phonePrimary,
                    ].join('  |  '),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: faint, fontSize: 10),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 7),
                color: const Color(0xFF1F4E33),
                child: Center(
                  child: Text(
                    'REPORT CARD  ·  ${card.term.toUpperCase()}',
                    style: TextStyle(
                      color: GlassLiquidTheme.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _fact('Pupil', card.studentName)),
                  Expanded(child: _fact('Adm. No', card.admissionNo)),
                ],
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _fact(
                      card.school.classNoun,
                      card.className.isEmpty ? '—' : card.className,
                    ),
                  ),
                  Expanded(
                    child: _fact(
                      'Position in ${card.school.classNoun.toLowerCase()}',
                      card.positionText,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Table(
                border: TableBorder.all(color: const Color(0xFFD8D5CC)),
                columnWidths: const {
                  0: FlexColumnWidth(3),
                  1: FlexColumnWidth(1),
                  2: FlexColumnWidth(1),
                },
                children: [
                  const TableRow(
                    decoration: BoxDecoration(color: Color(0xFF1F4E33)),
                    children: [
                      _Cell('Subject', header: true),
                      _Cell('Score', header: true),
                      _Cell('Grade', header: true),
                    ],
                  ),
                  for (final line in card.lines)
                    TableRow(
                      children: [
                        _Cell(line.subject),
                        _Cell(money.format(line.score)),
                        _Cell(card.gradeFor(line.score)),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _fact(
                'Average',
                '${money.format(card.average)}   (${card.grade})',
              ),
              _fact('Subjects marked', '${card.lines.length}'),
              // Aggregate and division only where they still exist. UNEB
              // removed both from UCE with the competency-based curriculum,
              // and printing them on a secondary card would be inventing a
              // number the ministry deleted.
              if (card.aggregate case final aggregate?)
                _fact(
                  'Aggregate (best ${card.school.aggregateSubjects})',
                  '$aggregate',
                ),
              if (card.division case final division?)
                _fact('Division', division),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(child: _signature('Class teacher')),
                  const SizedBox(width: 24),
                  Expanded(child: _signature('Head teacher')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Widget _fact(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 140,
          child: Text(
            label,
            style: const TextStyle(color: Color(0xFF6B6B6B), fontSize: 11),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: Color(0xFF1A1A1A),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );

  static Widget _signature(String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(height: 0.9, color: const Color(0xFF9A9A9A)),
      const SizedBox(height: 3),
      Text(
        label,
        style: const TextStyle(color: Color(0xFF6B6B6B), fontSize: 10),
      ),
    ],
  );
}

class _Cell extends StatelessWidget {
  const _Cell(this.text, {this.header = false});

  final String text;
  final bool header;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Text(
        text,
        style: TextStyle(
          color: header ? GlassLiquidTheme.textPrimary : const Color(0xFF1A1A1A),
          fontSize: 11.5,
          fontWeight: header ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
    );
  }
}

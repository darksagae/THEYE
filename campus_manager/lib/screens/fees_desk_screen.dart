import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/campus_manager_database.dart';
import '../services/receipt_service.dart';
import 'widgets.dart';
import 'package:theye_ui/theme.dart';

/// Tuition, billed per semester.
///
/// Per semester rather than as a running total, because that is how a bursar
/// is actually asked the question: a student is cleared for *this* semester or
/// they are not. The fee comes from the programme, so changing it once changes
/// it for everyone reading that degree rather than being typed per student.
class FeesDeskScreen extends StatefulWidget {
  const FeesDeskScreen({super.key});

  @override
  State<FeesDeskScreen> createState() => _FeesDeskScreenState();
}

class _FeesDeskScreenState extends State<FeesDeskScreen> {
  final _db = CampusDatabase.instance;

  List<Map<String, Object?>> _students = const [];
  List<Map<String, Object?>> _semesters = const [];
  int? _studentId;
  int? _semesterId;
  double _outstanding = 0;
  String _method = 'cash';
  String _query = '';
  bool _loading = true;
  String? _lastReceipt;
  Map<String, dynamic>? _lastPayment;

  final _amount = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final students = await _db.students(query: _query);
    final semesters = await _db.semesters();
    _semesterId ??= (await _db.currentSemester())?['id'] as int?;

    final outstanding = (_studentId != null && _semesterId != null)
        ? await _db.outstandingFor(_studentId!, _semesterId!)
        : 0.0;

    if (!mounted) return;
    setState(() {
      _students = students;
      _semesters = semesters;
      _outstanding = outstanding;
      _loading = false;
    });
  }

  Future<void> _take() async {
    final studentId = _studentId;
    final semesterId = _semesterId;
    if (studentId == null || semesterId == null) return;

    // Blank means "the whole outstanding balance", which is what a bursar
    // taking a full payment would otherwise have to retype.
    final typed = _amount.text.trim();
    final amount = typed.isEmpty ? _outstanding : double.tryParse(typed);
    if (amount == null) {
      _say('Enter an amount, or leave it blank to clear the balance.');
      return;
    }

    try {
      final receipt = await _db.takeFees(
        studentId: studentId,
        semesterId: semesterId,
        amount: amount,
        method: _method,
        operator: Session.instance.username,
      );
      _amount.clear();

      final student = _students.firstWhere(
        (s) => s['id'] == studentId,
        orElse: () => const {},
      );

      if (mounted) {
        setState(() {
          _lastReceipt = receipt;
          _lastPayment = {
            'receiptNo': receipt,
            'studentName': student['name'],
            'amount': amount,
            'method': _method,
            'at': DateTime.now(),
            // Captured now, before _load() below refreshes _outstanding to
            // its post-payment value.
            'outstandingBefore': _outstanding,
          };
        });
      }

      await _load();
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    }
  }

  Future<void> _printReceipt() async {
    final payment = _lastPayment;
    if (payment == null) return;

    try {
      final bytes = await ReceiptService.build(
        receiptNo: payment['receiptNo'] as String,
        at: payment['at'] as DateTime,
        operator: Session.instance.username,
        name: payment['studentName'] as String,
        amount: payment['amount'] as double,
        method: payment['method'] as String,
        feeDue: payment['outstandingBefore'] as double,
        feePaid: payment['amount'] as double,
      );
      if (!mounted) return;
      await ReceiptService.print(bytes);
    } catch (e) {
      _say('Failed to print receipt: $e');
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
    final currency = PosConfig.instance.profile.currency;
    final money = NumberFormat.currency(symbol: '$currency ', decimalDigits: 0);

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.point_of_sale,
        title: 'Fees Desk',
        pill: _loading ? null : '${_students.length} students',
      ),
      search: GlassSearchBar(
        hintText: 'Search by name or registration number',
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
                if (_semesters.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in _semesters)
                        SelectablePill(
                          label: (s['name'] ?? '') as String,
                          selected: s['id'] == _semesterId,
                          onTap: () {
                            setState(() => _semesterId = s['id'] as int);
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
                      Expanded(flex: 3, child: _studentList()),
                      const SizedBox(width: GlassLiquidTheme.spacingMedium),
                      Expanded(flex: 2, child: _payBox(money)),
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
        icon: Icons.school_outlined,
        title: 'No students',
        subtitle: 'Admit one on the Students screen.',
      );
    }
    return ListView.builder(
      itemCount: _students.length,
      itemBuilder: (context, i) {
        final s = _students[i];
        return GlassListCard(
          // A registration number is what the register holds; a face is what
          // tells the fees desk the right student is standing there.
          leading: PictureTile(
            name: (s['name'] ?? '') as String,
            path: s['photo_path'] as String?,
            size: 34,
          ),
          title: (s['name'] ?? '') as String,
          subtitle:
              '${s['registration_no']}  ·  '
              '${s['programme_code'] ?? 'no programme'}  ·  '
              'Year ${s['year_of_study']}',
          onTap: () {
            setState(() => _studentId = s['id'] as int);
            _load();
          },
        );
      },
    );
  }

  Widget _payBox(NumberFormat money) {
    if (_studentId == null) {
      return const GlassEmptyState(
        icon: Icons.touch_app_outlined,
        title: 'Pick a student',
        subtitle: 'Their balance and payment box appear here.',
      );
    }
    final student = _students.firstWhere(
      (s) => s['id'] == _studentId,
      orElse: () => const {},
    );
    final cleared = _outstanding <= 0;

    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            (student['name'] ?? '') as String,
            style: GlassLiquidTheme.heading3,
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                cleared ? 'Cleared' : 'Outstanding',
                style: GlassLiquidTheme.bodyLarge.copyWith(
                  color: GlassLiquidTheme.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                money.format(_outstanding),
                style: GlassLiquidTheme.bodyLarge.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cleared
                      ? GlassLiquidTheme.success
                      : GlassLiquidTheme.accentOrange,
                ),
              ),
            ],
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassInputField(
            controller: _amount,
            labelText: 'Amount',
            hintText: 'Blank clears the balance',
            keyboardType: TextInputType.number,
            onSubmitted: (_) => _take(),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingSmall),
          GlassSegmented<String>(
            selected: _method,
            options: const [
              ('cash', 'Cash', Icons.payments),
              ('mobile', 'Mobile', Icons.phone_android),
              ('bank', 'Bank', Icons.account_balance),
            ],
            onChanged: (v) => setState(() => _method = v),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          GlassButton(onPressed: _take, child: const Text('Take payment')),
          if (_lastReceipt != null) ...[
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            Text(
              'Receipt $_lastReceipt',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: GlassLiquidTheme.success),
            ),
            const SizedBox(height: GlassLiquidTheme.spacingSmall),
            GlassButton(
              onPressed: _printReceipt,
              child: const Text('Print receipt'),
            ),
          ],
        ],
      ),
    );
  }
}

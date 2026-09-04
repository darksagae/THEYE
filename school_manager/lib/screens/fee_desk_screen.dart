import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/school_manager_database.dart';
import '../services/receipt_service.dart';

/// Where fees are actually taken. The one screen a bursar lives in.
class FeeDeskScreen extends StatefulWidget {
  const FeeDeskScreen({super.key});

  @override
  State<FeeDeskScreen> createState() => _FeeDeskScreenState();
}

class _FeeDeskScreenState extends State<FeeDeskScreen> {
  final _db = SchoolDatabase.instance;
  final _amount = TextEditingController();

  List<Map<String, Object?>> _students = const [];
  Map<String, Object?>? _selected;
  double _due = 0;
  double _paid = 0;
  String _method = 'cash';
  String _query = '';
  bool _busy = false;
  String? _lastReceipt;
  Map<String, dynamic>? _lastPayment;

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
    if (!mounted) return;
    setState(() => _students = students);
  }

  Future<void> _select(Map<String, Object?> student) async {
    final id = student['id'] as int;
    final due = await _db.feesDueFor(id);
    final paid = await _db.feesPaidBy(id);
    if (!mounted) return;
    setState(() {
      _selected = student;
      _due = due;
      _paid = paid;
      _lastReceipt = null;
      _lastPayment = null;
    });
  }

  Future<void> _take() async {
    final student = _selected;
    if (student == null) return;
    final amount = double.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) {
      _toast('Enter an amount greater than zero');
      return;
    }

    setState(() => _busy = true);
    try {
      final receipt = await _db.takeFeePayment(
        studentId: student['id'] as int,
        amount: amount,
        method: _method,
        operator: Session.instance.username,
      );
      _amount.clear();
      await _select(student);
      if (mounted) {
        setState(() {
          _lastReceipt = receipt;
          _lastPayment = {
            'receiptNo': receipt,
            'studentId': student['id'],
            'studentName': student['name'],
            'studentAdmissionNo': student['admission_no'],
            'amount': amount,
            'method': _method,
            'at': DateTime.now(),
          };
        });
      }
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _printReceipt() async {
    final payment = _lastPayment;
    if (payment == null) return;

    try {
      final feeItems = await _db.feeItemsFor(payment['studentId'] as int);
      final bytes = await ReceiptService.build(
        receiptNo: payment['receiptNo'] as String,
        at: payment['at'] as DateTime,
        operator: Session.instance.username,
        studentName: payment['studentName'] as String,
        studentAdmissionNo: payment['studentAdmissionNo'] as String,
        amount: payment['amount'] as double,
        method: payment['method'] as String,
        term: '',
        feeDue: _due,
        feePaid: _paid,
        feeItems: feeItems,
      );
      if (!mounted) return;
      await ReceiptService.print(bytes);
    } catch (e) {
      _toast('Failed to print receipt: $e');
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final currency = PosConfig.instance.profile.currency;
    final money = NumberFormat.currency(symbol: '$currency ', decimalDigits: 0);
    final selected = _selected;
    final balance = _due - _paid;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.point_of_sale,
        title: 'Fee Desk',
        pill: '${_students.length} students',
      ),
      search: GlassSearchBar(
        hintText: 'Search by name or admission number',
        onChanged: (q) {
          _query = q;
          _load();
        },
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: _students.isEmpty
                ? const GlassEmptyState(
                    icon: Icons.school_outlined,
                    title: 'No students yet',
                    subtitle: 'Add them from the Students screen.',
                  )
                : ListView.builder(
                    itemCount: _students.length,
                    itemBuilder: (context, i) {
                      final s = _students[i];
                      return GlassListCard(
                        // A name and an admission number are what the register
                        // holds; a face is what tells the bursar the right
                        // child is standing at the desk.
                        leading: PictureTile(
                          name: (s['name'] ?? '') as String,
                          path: s['photo_path'] as String?,
                          size: 34,
                        ),
                        title: (s['name'] ?? '') as String,
                        subtitle:
                            '${s['admission_no']}  ·  ${s['class_name'] ?? 'no class'}',
                        onTap: () => _select(s),
                      );
                    },
                  ),
          ),
          const SizedBox(width: GlassLiquidTheme.spacingMedium),
          Expanded(
            flex: 2,
            child: selected == null
                ? const GlassEmptyState(
                    icon: Icons.touch_app_outlined,
                    title: 'Pick a student',
                    subtitle: 'Their balance and payment box appear here.',
                  )
                : GlassPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            PictureTile(
                              name: (selected['name'] ?? '') as String,
                              path: selected['photo_path'] as String?,
                              size: 52,
                            ),
                            const SizedBox(
                              width: GlassLiquidTheme.spacingMedium,
                            ),
                            Expanded(
                              child: Text(
                                (selected['name'] ?? '') as String,
                                style: GoogleFonts.poppins(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w600,
                                  color: GlassLiquidTheme.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingMedium),
                        _row('Charged', money.format(_due)),
                        _row('Paid', money.format(_paid)),
                        _row(
                          'Balance',
                          money.format(balance),
                          emphasis: balance > 0,
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingLarge),
                        GlassInputField(
                          controller: _amount,
                          labelText: 'Amount',
                          keyboardType: TextInputType.number,
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingMedium),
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
                        GlassButton(
                          onPressed: _busy ? null : _take,
                          isLoading: _busy,
                          child: const Text('Take payment'),
                        ),
                        if (_lastReceipt != null) ...[
                          const SizedBox(height: GlassLiquidTheme.spacingSmall),
                          Text(
                            'Receipt $_lastReceipt',
                            textAlign: TextAlign.center,
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              color: GlassLiquidTheme.success,
                            ),
                          ),
                          const SizedBox(height: GlassLiquidTheme.spacingSmall),
                          GlassButton(
                            onPressed: _printReceipt,
                            child: const Text('Print receipt'),
                          ),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool emphasis = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.poppins(
            fontSize: 13,
            color: GlassLiquidTheme.textTertiary,
          ),
        ),
        Text(
          value,
          style: GoogleFonts.poppins(
            fontSize: 14,
            fontWeight: emphasis ? FontWeight.w600 : FontWeight.w400,
            color: emphasis
                ? GlassLiquidTheme.warning
                : GlassLiquidTheme.textPrimary,
          ),
        ),
      ],
    ),
  );
}

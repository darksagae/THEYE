import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/secondary_manager_database.dart';
import '../services/receipt_service.dart';
import 'widgets.dart';

/// Where fees are taken. The one screen a bursar lives in.
///
/// Fees are charged **per term**, not once a year, so the term is a selector
/// at the top rather than an assumption: a balance shown without saying which
/// term it belongs to is the fastest way to send a parent away angry.
class FeeDeskScreen extends StatefulWidget {
  const FeeDeskScreen({super.key});

  @override
  State<FeeDeskScreen> createState() => _FeeDeskScreenState();
}

class _FeeDeskScreenState extends State<FeeDeskScreen> {
  final _db = SecondaryDatabase.instance;
  final _amount = TextEditingController();

  List<Map<String, Object?>> _students = const [];
  List<Map<String, Object?>> _terms = const [];
  Map<String, Object?>? _selected;
  int? _termId;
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
    final terms = await _db.terms();
    if (_termId == null) {
      final current = await _db.currentTerm();
      _termId = (current ?? (terms.isEmpty ? null : terms.first))?['id'] as int?;
    }
    final students = await _db.students(query: _query);
    if (!mounted) return;
    setState(() {
      _terms = terms;
      _students = students;
    });
    final selected = _selected;
    if (selected != null) await _select(selected);
  }

  Future<void> _select(Map<String, Object?> student) async {
    final id = student['id'] as int;
    final due = await _db.feesDueFor(id, termId: _termId);
    final paid = await _db.feesPaidBy(id, termId: _termId);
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
      _say('Enter an amount greater than zero');
      return;
    }

    setState(() => _busy = true);
    try {
      final receipt = await _db.takeFeePayment(
        studentId: student['id'] as int,
        amount: amount,
        method: _method,
        operator: Session.instance.username,
        termId: _termId,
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
            'amount': amount,
            'method': _method,
            'at': DateTime.now(),
          };
        });
      }
    } on ArgumentError catch (e) {
      _say(e.message.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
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
        duTotal: _due,
        duPaid: _paid,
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_terms.isNotEmpty) ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final term in _terms)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: SelectablePill(
                        label: (term['name'] ?? '') as String,
                        selected: term['id'] == _termId,
                        onTap: () {
                          setState(() => _termId = term['id'] as int);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
          ],
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: _students.isEmpty
                      ? const GlassEmptyState(
                          icon: Icons.school_outlined,
                          title: 'No students yet',
                          subtitle: 'Admit them on the Students screen.',
                        )
                      : ListView.builder(
                          itemCount: _students.length,
                          itemBuilder: (context, i) {
                            final s = _students[i];
                            final photo = (s['photo_path'] ?? '') as String;
                            return GlassListCard(
                              leading: PersonPhoto(
                                name: (s['name'] ?? '') as String,
                                photoPath: photo.isEmpty ? null : photo,
                                size: 50,
                              ),
                              title: (s['name'] ?? '') as String,
                              subtitle:
                                  '${s['admission_no']}  ·  '
                                  '${s['class_name'] ?? 'no class'}',
                              chips: [
                                if (s['level'] == SecondaryDatabase.levelA)
                                  const GlassChip(
                                    label: 'A-level',
                                    color: GlassLiquidTheme.accentPurple,
                                  ),
                              ],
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
                          subtitle:
                              'Their balance and payment box appear here.',
                        )
                      : GlassPanel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                children: [
                                  PersonPhoto(
                                    name: (selected['name'] ?? '') as String,
                                    photoPath:
                                        ((selected['photo_path'] ?? '')
                                                as String)
                                            .isEmpty
                                        ? null
                                        : selected['photo_path'] as String,
                                    size: 44,
                                  ),
                                  const SizedBox(
                                    width: GlassLiquidTheme.spacingMedium,
                                  ),
                                  Expanded(
                                    child: Text(
                                      (selected['name'] ?? '') as String,
                                      style: GoogleFonts.poppins(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w600,
                                        color: GlassLiquidTheme.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(
                                height: GlassLiquidTheme.spacingMedium,
                              ),
                              _row('Charged', money.format(_due)),
                              _row('Paid', money.format(_paid)),
                              _row(
                                'Balance',
                                money.format(balance),
                                emphasis: balance > 0,
                              ),
                              const SizedBox(
                                height: GlassLiquidTheme.spacingLarge,
                              ),
                              GlassInputField(
                                controller: _amount,
                                labelText: 'Amount',
                                keyboardType: TextInputType.number,
                              ),
                              const SizedBox(
                                height: GlassLiquidTheme.spacingMedium,
                              ),
                              GlassSegmented<String>(
                                selected: _method,
                                options: const [
                                  ('cash', 'Cash', Icons.payments),
                                  ('mobile', 'Mobile', Icons.phone_android),
                                  ('bank', 'Bank', Icons.account_balance),
                                ],
                                onChanged: (v) => setState(() => _method = v),
                              ),
                              const SizedBox(
                                height: GlassLiquidTheme.spacingMedium,
                              ),
                              GlassButton(
                                onPressed: _busy ? null : _take,
                                isLoading: _busy,
                                child: const Text('Take payment'),
                              ),
                              if (_lastReceipt != null) ...[
                                const SizedBox(
                                  height: GlassLiquidTheme.spacingSmall,
                                ),
                                Text(
                                  'Receipt $_lastReceipt',
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.poppins(
                                    fontSize: 12,
                                    color: GlassLiquidTheme.success,
                                  ),
                                ),
                                const SizedBox(
                                  height: GlassLiquidTheme.spacingSmall,
                                ),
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

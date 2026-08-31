import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/property_manager_database.dart';
import '../services/receipt_service.dart';

/// Live leases and what each owes, with the payment box beside it.
class RentDeskScreen extends StatefulWidget {
  const RentDeskScreen({super.key});

  @override
  State<RentDeskScreen> createState() => _RentDeskScreenState();
}

class _RentDeskScreenState extends State<RentDeskScreen> {
  final _db = PropertyDatabase.instance;
  final _amount = TextEditingController();

  List<Map<String, Object?>> _leases = const [];
  Map<String, Object?>? _selected;
  double _charged = 0;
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
    final leases = await _db.activeLeases(query: _query);
    if (!mounted) return;
    setState(() => _leases = leases);
  }

  Future<void> _select(Map<String, Object?> lease) async {
    final id = lease['lease_id'] as int;
    final charged = await _db.chargedOn(id);
    final paid = await _db.paidOn(id);
    if (!mounted) return;
    setState(() {
      _selected = lease;
      _charged = charged;
      _paid = paid;
      _lastReceipt = null;
      _lastPayment = null;
    });
  }

  Future<void> _raiseThisMonth() async {
    final lease = _selected;
    if (lease == null) return;
    final now = DateTime.now();
    final period = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    await _db.raiseRent(lease['lease_id'] as int, period);
    await _select(lease);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Rent raised for $period')),
      );
    }
  }

  Future<void> _take() async {
    final lease = _selected;
    if (lease == null) return;
    final amount = double.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter an amount greater than zero')),
      );
      return;
    }

    setState(() => _busy = true);
    try {
      final receipt = await _db.takeRent(
        leaseId: lease['lease_id'] as int,
        amount: amount,
        method: _method,
        operator: Session.instance.username,
      );
      _amount.clear();
      await _select(lease);
      if (mounted) {
        setState(() {
          _lastReceipt = receipt;
          _lastPayment = {
            'receiptNo': receipt,
            'tenantName': lease['tenant'],
            'amount': amount,
            'method': _method,
            'at': DateTime.now(),
          };
        });
      }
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
        name: payment['tenantName'] as String,
        amount: payment['amount'] as double,
        method: payment['method'] as String,
        feeDue: _charged,
        feePaid: _paid,
      );
      if (!mounted) return;
      await ReceiptService.print(bytes);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to print receipt: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = PosConfig.instance.profile.currency;
    final money = NumberFormat.currency(symbol: '$currency ', decimalDigits: 0);
    final lease = _selected;
    final arrears = _charged - _paid;

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.point_of_sale,
        title: 'Rent Desk',
        pill: '${_leases.length} active leases',
      ),
      search: GlassSearchBar(
        hintText: 'Search tenant or unit',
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
            child: _leases.isEmpty
                ? const GlassEmptyState(
                    icon: Icons.home_work_outlined,
                    title: 'No active leases',
                    subtitle: 'Add a property, a unit and a tenant first.',
                  )
                : ListView.builder(
                    itemCount: _leases.length,
                    itemBuilder: (context, i) {
                      final l = _leases[i];
                      return GlassListCard(
                        title: (l['tenant'] ?? '') as String,
                        subtitle: '${l['property']} · ${l['unit']}',
                        onTap: () => _select(l),
                      );
                    },
                  ),
          ),
          const SizedBox(width: GlassLiquidTheme.spacingMedium),
          Expanded(
            flex: 2,
            child: lease == null
                ? const GlassEmptyState(
                    icon: Icons.touch_app_outlined,
                    title: 'Pick a lease',
                  )
                : GlassPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${lease['tenant']}',
                          style: GoogleFonts.poppins(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: GlassLiquidTheme.textPrimary,
                          ),
                        ),
                        Text(
                          '${lease['property']} · ${lease['unit']}',
                          style: GoogleFonts.poppins(
                            fontSize: 12,
                            color: GlassLiquidTheme.textTertiary,
                          ),
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingMedium),
                        _row('Charged', money.format(_charged)),
                        _row('Paid', money.format(_paid)),
                        _row(
                          'Arrears',
                          money.format(arrears),
                          emphasis: arrears > 0,
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingMedium),
                        GlassButton(
                          onPressed: _raiseThisMonth,
                          child: const Text("Raise this month's rent"),
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingLarge),
                        GlassInputField(
                          controller: _amount,
                          labelText: 'Amount received',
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

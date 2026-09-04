import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/membership_manager_database.dart';
import '../services/receipt_service.dart';

/// Check people in, and sell them a plan when they have lapsed.
class FrontDeskScreen extends StatefulWidget {
  const FrontDeskScreen({super.key});

  @override
  State<FrontDeskScreen> createState() => _FrontDeskScreenState();
}

class _FrontDeskScreenState extends State<FrontDeskScreen> {
  final _db = MembershipDatabase.instance;

  List<Map<String, Object?>> _members = const [];
  List<Map<String, Object?>> _plans = const [];
  List<Map<String, Object?>> _recent = const [];
  String _query = '';
  String _method = 'cash';
  bool _loading = true;
  Map<String, dynamic>? _lastPayment;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final members = await _db.members(query: _query);
    final plans = await _db.plans();
    final recent = await _db.recentCheckIns(limit: 12);
    if (!mounted) return;
    setState(() {
      _members = members;
      _plans = plans;
      _recent = recent;
      _loading = false;
    });
  }

  Future<void> _checkIn(Map<String, Object?> member) async {
    final decision = await _db.checkIn(member['id'] as int);
    await _load();
    if (!mounted) return;

    // A refusal says which refusal it is. Somebody on hold needs their hold
    // lifting; somebody lapsed needs to buy a plan. Offering a plan to the
    // first is both wrong and slightly insulting.
    final message = decision.allowed
        ? '${member['name']} \u2014 welcome in'
        : decision.isOnHold
        ? '${member['name']} \u2014 on hold until '
              '${DateFormat('d MMM').format(decision.holdEndsOn!)}'
        : '${member['name']} \u2014 ${decision.reason.toLowerCase()}';

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: decision.allowed
            ? GlassLiquidTheme.success
            : GlassLiquidTheme.warning,
      ),
    );
    if (!decision.allowed && !decision.isOnHold) await _offerPlan(member);
  }

  Future<void> _offerPlan(Map<String, Object?> member) async {
    if (_plans.isEmpty) return;
    var planId = _plans.first['id'] as int;

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setInner) => GlassDialog(
          title: 'Sell a plan to ${member['name']}',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassSegmented<int>(
                selected: planId,
                options: [
                  for (final p in _plans)
                    (
                      p['id'] as int,
                      '${p['name']} · ${(p['price'] as num).toStringAsFixed(0)}',
                      null,
                    ),
                ],
                onChanged: (v) => setInner(() => planId = v),
              ),
              const SizedBox(height: GlassLiquidTheme.spacingMedium),
              GlassSegmented<String>(
                selected: _method,
                options: const [
                  ('cash', 'Cash', Icons.payments),
                  ('mobile', 'Mobile', Icons.phone_android),
                  ('bank', 'Bank', Icons.account_balance),
                ],
                onChanged: (v) => setInner(() => _method = v),
              ),
            ],
          ),
          actions: [
            GlassDialogButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(context).pop(false),
            ),
            GlassDialogButton(
              label: 'Sell',
              primary: true,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final result = await _db.sellPlan(
      memberId: member['id'] as int,
      planId: planId,
      method: _method,
      operator: Session.instance.username,
    );

    final planName =
        _plans.firstWhere(
              (p) => p['id'] == planId,
              orElse: () => const {},
            )['name']
            as String? ??
        'Plan';
    final planPrice =
        _plans.firstWhere(
              (p) => p['id'] == planId,
              orElse: () => const {},
            )['price']
            as num? ??
        0;

    if (mounted) {
      setState(() {
        _lastPayment = {
          'receiptNo': result.receiptNo,
          'memberName': member['name'],
          'planName': planName,
          'amount': planPrice.toDouble(),
          'method': _method,
          'at': DateTime.now(),
        };
      });
    }

    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${result.receiptNo} — good until '
          '${DateFormat('d MMM yyyy').format(result.endsOn)}',
        ),
        action: SnackBarAction(label: 'Print', onPressed: _printReceipt),
      ),
    );
  }

  Future<void> _printReceipt() async {
    final payment = _lastPayment;
    if (payment == null) return;

    try {
      final bytes = await ReceiptService.build(
        receiptNo: payment['receiptNo'] as String,
        at: payment['at'] as DateTime,
        operator: Session.instance.username,
        memberName: payment['memberName'] as String,
        amount: payment['amount'] as double,
        method: payment['method'] as String,
        duTotal: payment['amount'] as double,
        duPaid: 0,
      );
      if (!mounted) return;
      await ReceiptService.print(bytes);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to print receipt: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final when = DateFormat('HH:mm');

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.door_front_door,
        title: 'Front Desk',
        pill: '${_members.length} members',
      ),
      search: GlassSearchBar(
        hintText: 'Search name or member number',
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
                Expanded(
                  flex: 3,
                  child: _members.isEmpty
                      ? const GlassEmptyState(
                          icon: Icons.badge_outlined,
                          title: 'No members yet',
                          subtitle: 'Add them from the Members screen.',
                        )
                      : ListView.builder(
                          itemCount: _members.length,
                          itemBuilder: (context, i) {
                            final m = _members[i];
                            final expires = DateTime.tryParse(
                              (m['expires_on'] ?? '') as String,
                            );
                            final current =
                                expires != null &&
                                !expires.isBefore(DateTime.now());
                            return GlassListCard(
                              // The one that earns the photograph. Checking
                              // somebody in is identity work: the desk is
                              // deciding whether the person in front of them
                              // is the person whose subscription is paid, and
                              // a name on a screen does not settle that.
                              leading: PictureTile(
                                name: (m['name'] ?? '') as String,
                                path: m['photo_path'] as String?,
                                size: 40,
                              ),
                              title: (m['name'] ?? '') as String,
                              subtitle: expires == null
                                  ? '${m['member_no']} · never subscribed'
                                  : '${m['member_no']} · '
                                        '${current ? 'until' : 'lapsed'} '
                                        '${DateFormat('d MMM yyyy').format(expires)}',
                              chips: [
                                GlassChip(
                                  label: current ? 'current' : 'lapsed',
                                  color: current
                                      ? GlassLiquidTheme.success
                                      : GlassLiquidTheme.warning,
                                ),
                              ],
                              onTap: () => _checkIn(m),
                            );
                          },
                        ),
                ),
                const SizedBox(width: GlassLiquidTheme.spacingMedium),
                Expanded(
                  flex: 2,
                  child: GlassPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Recent check-ins',
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: GlassLiquidTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingSmall),
                        if (_recent.isEmpty)
                          Text(
                            'Nobody in yet today.',
                            style: GoogleFonts.poppins(
                              fontSize: 13,
                              color: GlassLiquidTheme.textTertiary,
                            ),
                          ),
                        for (final c in _recent)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                Icon(
                                  ((c['allowed'] ?? 0) as int) == 1
                                      ? Icons.check_circle
                                      : Icons.block,
                                  size: 15,
                                  color: ((c['allowed'] ?? 0) as int) == 1
                                      ? GlassLiquidTheme.success
                                      : GlassLiquidTheme.warning,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    (c['name'] ?? '') as String,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.poppins(
                                      fontSize: 13,
                                      color: GlassLiquidTheme.textSecondary,
                                    ),
                                  ),
                                ),
                                Text(
                                  when.format(
                                    DateTime.tryParse(
                                          (c['at'] ?? '') as String,
                                        ) ??
                                        DateTime.now(),
                                  ),
                                  style: GoogleFonts.poppins(
                                    fontSize: 12,
                                    color: GlassLiquidTheme.textTertiary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

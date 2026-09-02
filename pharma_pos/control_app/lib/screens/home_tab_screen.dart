import 'dart:async';

import 'package:flutter/material.dart';

import '../services/cloud_api.dart';
import 'package:intl/intl.dart';

import '../config/app_branding.dart';
import '../theme/leon_theme.dart';
import '../widgets/branch_selector.dart';
import '../widgets/control_states.dart';
import '../widgets/leon/leon_bezel_card.dart';
import '../widgets/leon/leon_section_header.dart';

/// The live overview. Fetches the portal summary and auto-refreshes every 30s,
/// mirroring the car sales control app's own home tab.
class HomeTabScreen extends StatefulWidget {
  const HomeTabScreen({super.key});

  @override
  State<HomeTabScreen> createState() => _HomeTabScreenState();
}

class _HomeTabScreenState extends State<HomeTabScreen> {
  final _money = NumberFormat('#,##0');
  Map<String, dynamic>? _data;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer =
        Timer.periodic(const Duration(seconds: 30), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) setState(() => _error = null);
    try {
      final d = await CloudApi.instance.overview();
      if (mounted) setState(() => _data = d);
    } catch (e) {
      if (mounted && !silent) {
        setState(() => _error = e.toString().replaceAll('Exception: ', ''));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
          children: [
            _hero(),
            const SizedBox(height: 12),
            BranchSelector(onChanged: _load),
            const SizedBox(height: 8),
            if (_error != null && _data == null)
              SizedBox(
                  height: 300,
                  child: ControlError(error: _error!, onRetry: _load))
            else if (_data == null)
              const SizedBox(height: 300, child: ControlLoading())
            else ...[
              const LeonSectionHeader('Today at a glance'),
              const SizedBox(height: 12),
              _grid(_data!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _hero() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: leonHeroGradient,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.point_of_sale_rounded,
                color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(AppBranding.companyName,
                  style: LeonTypography.sans(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
            ),
            Text('LIVE',
                style: LeonTypography.mono(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: Colors.white.withValues(alpha: 0.7),
                    letterSpacing: 1.5)),
          ]),
          const SizedBox(height: 14),
          Text('Control Center',
              style: LeonTypography.heading(fontSize: 26, color: Colors.white)),
          const SizedBox(height: 4),
          Text('Auto-refreshing every 30 seconds',
              style: LeonTypography.sans(
                  fontSize: 11, color: Colors.white.withValues(alpha: 0.7))),
        ],
      ),
    );
  }

  Widget _grid(Map<String, dynamic> s) {
    final cards = [
      _stat('Sales today', _money.format(s['salesToday'] ?? 0),
          Icons.today_rounded),
      _stat('Sales this week', _money.format(s['salesWeek'] ?? 0),
          Icons.calendar_view_week_rounded),
      _stat('Open loans', _money.format(s['loansOutstanding'] ?? 0),
          Icons.credit_score_rounded),
      _stat('Low stock items', '${s['lowStock'] ?? 0}',
          Icons.warning_amber_rounded),
      _stat('Expenses this month', _money.format(s['expensesMonth'] ?? 0),
          Icons.payments_rounded),
      _stat('Staff on shift', '${s['onShift'] ?? 0}', Icons.groups_rounded),
    ];
    // Capped by card *width*, not by column count — the same delegate the
    // other three control apps use.
    //
    // This app is the one that got a fixed `crossAxisCount` of three, and on
    // a phone that is right. On a 1280px desktop window it made each card
    // 415px wide by 268 tall, with a number and a label sitting in the corner
    // of an otherwise empty box. Every control app runs on android, iOS,
    // Linux and Windows; a grid that only reads well on one of them is a grid
    // that reads badly on three.
    return GridView.extent(
      maxCrossAxisExtent: 260,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.9,
      children: cards,
    );
  }

  Widget _stat(String label, String value, IconData icon) {
    return LeonBezelCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Icon(icon, size: 20, color: LeonColors.accent),
          const Spacer(),
          Text(value, style: LeonTypography.num(fontSize: 20)),
          const SizedBox(height: 2),
          Text(label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: LeonTypography.sans(
                  fontSize: 11, color: LeonColors.secondary)),
        ],
      ),
    );
  }
}

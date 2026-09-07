import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../brokers/broker.dart';
import '../db/forex_terminal_database.dart';
import '../instruments.dart';
import '../trading/desk.dart';

/// What is open now, and every order that was ever attempted.
///
/// The two halves are on one screen on purpose. "Why am I not in this trade?"
/// is answered by the orders list, not by the positions list, and putting
/// them a tab apart is how that question goes unanswered.
class PositionsScreen extends StatefulWidget {
  const PositionsScreen({super.key});

  @override
  State<PositionsScreen> createState() => _PositionsScreenState();
}

class _PositionsScreenState extends State<PositionsScreen> {
  final _money = NumberFormat('#,##0.00');
  final _when = DateFormat('dd MMM HH:mm');

  List<Position> _open = const [];
  List<Map<String, Object?>> _orders = const [];
  StreamSubscription<List<Position>>? _watch;

  @override
  void initState() {
    super.initState();
    _load();
    if (TradingDesk.isConfigured) {
      _watch = TradingDesk.instance.broker.positions().listen((p) async {
        await ForexDatabase.instance.replacePositions(p);
        if (mounted) setState(() => _open = p);
      });
    }
  }

  @override
  void dispose() {
    _watch?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final db = ForexDatabase.instance;
    final orders = await db.recentOrders(limit: 60);
    // Read the mirror, do not wait to be told. The broker's positions stream
    // is a broadcast with nothing to replay, so a screen that only listened
    // showed an empty panel over a full table every time it was opened.
    final open = await db.openPositions();
    if (mounted) {
      setState(() {
        _orders = orders;
        _open = open;
      });
    }
  }

  Future<void> _close(Position p) async {
    final ack = await TradingDesk.instance.close(p.brokerId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ack.accepted ? 'Closed ${symbolLabel(p.symbol)}.' : ack.error!,
        ),
        backgroundColor: ack.accepted ? null : GlassLiquidTheme.accentRed,
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.layers_rounded,
        title: 'Positions',
        pill: '${_open.length} open',
        actions: [
          GlassActionButton(
            icon: Icons.refresh,
            label: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: GlassPanel(
              child: _open.isEmpty
                  ? const GlassEmptyState(
                      icon: Icons.layers_outlined,
                      title: 'Nothing open',
                      subtitle: 'Positions you take appear here.',
                    )
                  : ListView.builder(
                      itemCount: _open.length,
                      itemBuilder: (_, i) {
                        final p = _open[i];
                        final profit = p.profit;
                        return GlassListCard(
                          title:
                              '${p.side.label} ${p.size} '
                              '${symbolLabel(p.symbol)}',
                          subtitle:
                              'in ${p.entry}  ·  ${_when.format(p.openedAt)}',
                          chips: [
                            if (profit != null)
                              GlassChip(
                                label: _money.format(profit),
                                color: profit >= 0
                                    ? GlassLiquidTheme.accentGreen
                                    : GlassLiquidTheme.accentRed,
                              ),
                          ],
                          trailing: TextButton(
                            onPressed: () => _close(p),
                            child: const Text('Close'),
                          ),
                        );
                      },
                    ),
            ),
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          SizedBox(height: 250, child: _ordersPanel()),
        ],
      ),
    );
  }

  Widget _ordersPanel() => GlassPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Orders',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _orders.isEmpty
              ? const GlassEmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'No orders yet',
                )
              : ListView.builder(
                  itemCount: _orders.length,
                  itemBuilder: (_, i) {
                    final o = _orders[i];
                    final refused = o['status'] == 'refused';
                    return ListTile(
                      dense: true,
                      leading: Icon(
                        refused ? Icons.block : Icons.check_circle_outline,
                        size: 18,
                        color: refused
                            ? GlassLiquidTheme.accentRed
                            : GlassLiquidTheme.accentGreen,
                      ),
                      title: Text(
                        '${o['side']} ${o['size']} '
                        '${symbolLabel('${o['symbol']}')}'
                        '${o['is_demo'] == 1 ? '' : '  [LIVE]'}',
                        style: const TextStyle(fontSize: 13),
                      ),
                      // The reason is the whole value of this row. A refused
                      // order with its reason hidden behind a tap is a
                      // support call.
                      subtitle: Text(
                        refused
                            ? '${o['error']}'
                            : 'at ${o['fill_price'] ?? '—'}',
                        style: TextStyle(
                          fontSize: 11,
                          color: refused
                              ? GlassLiquidTheme.accentRed
                              : GlassLiquidTheme.textTertiary,
                        ),
                      ),
                      trailing: Text(
                        _when.format(DateTime.parse(o['sent_at'] as String)),
                        style: TextStyle(
                          fontSize: 11,
                          color: GlassLiquidTheme.textTertiary,
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    ),
  );
}

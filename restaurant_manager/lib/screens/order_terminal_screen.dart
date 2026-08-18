import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/restaurant_manager_database.dart';

/// Take an order, send it to the kitchen, settle the bill.
class OrderTerminalScreen extends StatefulWidget {
  const OrderTerminalScreen({super.key});

  @override
  State<OrderTerminalScreen> createState() => _OrderTerminalScreenState();
}

class _OrderTerminalScreenState extends State<OrderTerminalScreen> {
  final _db = RestaurantDatabase.instance;

  List<Map<String, Object?>> _orders = const [];
  List<Map<String, Object?>> _menu = const [];
  List<Map<String, Object?>> _lines = const [];
  int? _orderId;
  String? _ticketNo;
  double _total = 0;
  String _method = 'cash';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final orders = await _db.openOrders();
    final menu = await _db.menu();
    if (!mounted) return;
    setState(() {
      _orders = orders;
      _menu = menu;
      _loading = false;
    });
    if (_orderId != null) await _select(_orderId!);
  }

  Future<void> _select(int orderId) async {
    final lines = await _db.linesOf(orderId);
    final total = await _db.orderTotal(orderId);
    final match = _orders.where((o) => o['id'] == orderId);
    if (!mounted) return;
    setState(() {
      _orderId = orderId;
      _ticketNo = match.isEmpty
          ? _ticketNo
          : match.first['ticket_no'] as String;
      _lines = lines;
      _total = total;
    });
  }

  Future<void> _newOrder() async {
    final result = await _db.openOrder(
      operator: Session.instance.username,
    );
    await _load();
    await _select(result.orderId);
    if (mounted) setState(() => _ticketNo = result.ticketNo);
  }

  Future<void> _add(Map<String, Object?> item) async {
    final id = _orderId;
    if (id == null) return;
    try {
      await _db.addLine(orderId: id, menuItemId: item['id'] as int);
      await _load();
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    }
  }

  Future<void> _send() async {
    final id = _orderId;
    if (id == null) return;
    try {
      await _db.sendToKitchen(id);
      await _load();
      _toast('Sent to the kitchen');
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
    }
  }

  Future<void> _settle() async {
    final id = _orderId;
    if (id == null) return;
    try {
      final total = await _db.settle(
        orderId: id,
        method: _method,
        operator: Session.instance.username,
      );
      setState(() {
        _orderId = null;
        _lines = const [];
        _total = 0;
      });
      await _load();
      _toast('Settled $_ticketNo — $total');
    } on ArgumentError catch (e) {
      _toast(e.message.toString());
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

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.point_of_sale,
        title: 'Order Terminal',
        pill: '${_orders.length} open',
        actions: [
          GlassActionButton(
            icon: Icons.add,
            label: 'New ticket',
            onPressed: _newOrder,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Open tickets
                Expanded(
                  flex: 2,
                  child: _orders.isEmpty
                      ? const GlassEmptyState(
                          icon: Icons.receipt_outlined,
                          title: 'No open tickets',
                          subtitle: 'Start one with New ticket.',
                        )
                      : ListView.builder(
                          itemCount: _orders.length,
                          itemBuilder: (context, i) {
                            final o = _orders[i];
                            return GlassListCard(
                              title: (o['ticket_no'] ?? '') as String,
                              subtitle:
                                  '${o['table_label'] ?? RestaurantDatabase.kindLabel((o['kind'] ?? '') as String)} · '
                                  '${money.format(((o['total'] ?? 0) as num).toDouble())}',
                              chips: [
                                GlassChip(
                                  label: (o['status'] ?? '') as String,
                                  color: switch (o['status']) {
                                    'ready' => GlassLiquidTheme.success,
                                    'sent' => GlassLiquidTheme.accentBlue,
                                    _ => GlassLiquidTheme.textTertiary,
                                  },
                                ),
                              ],
                              onTap: () => _select(o['id'] as int),
                            );
                          },
                        ),
                ),
                const SizedBox(width: GlassLiquidTheme.spacingMedium),
                // Menu
                Expanded(
                  flex: 2,
                  child: GlassPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Menu',
                          style: GoogleFonts.poppins(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: GlassLiquidTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingSmall),
                        Expanded(
                          child: _menu.isEmpty
                              ? Text(
                                  'Add dishes on the Menu screen.',
                                  style: GoogleFonts.poppins(
                                    fontSize: 13,
                                    color: GlassLiquidTheme.textTertiary,
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: _menu.length,
                                  itemBuilder: (context, i) {
                                    final m = _menu[i];
                                    return ListTile(
                                      dense: true,
                                      enabled: _orderId != null,
                                      title: Text(
                                        (m['name'] ?? '') as String,
                                        style: GoogleFonts.poppins(
                                          fontSize: 13,
                                          color: GlassLiquidTheme.textPrimary,
                                        ),
                                      ),
                                      trailing: Text(
                                        money.format(
                                          ((m['price'] ?? 0) as num).toDouble(),
                                        ),
                                        style: GoogleFonts.poppins(
                                          fontSize: 12,
                                          color:
                                              GlassLiquidTheme.textTertiary,
                                        ),
                                      ),
                                      onTap: () => _add(m),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: GlassLiquidTheme.spacingMedium),
                // The ticket
                Expanded(
                  flex: 2,
                  child: _orderId == null
                      ? const GlassEmptyState(
                          icon: Icons.touch_app_outlined,
                          title: 'Pick or start a ticket',
                        )
                      : GlassPanel(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                _ticketNo ?? '',
                                style: GoogleFonts.poppins(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  color: GlassLiquidTheme.textPrimary,
                                ),
                              ),
                              const SizedBox(
                                height: GlassLiquidTheme.spacingSmall,
                              ),
                              Expanded(
                                child: ListView(
                                  children: [
                                    for (final l in _lines)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 3,
                                        ),
                                        child: Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${((l['quantity'] ?? 1) as num).toStringAsFixed(0)}× ${l['name']}',
                                                style: GoogleFonts.poppins(
                                                  fontSize: 13,
                                                  color: GlassLiquidTheme
                                                      .textSecondary,
                                                ),
                                              ),
                                            ),
                                            Text(
                                              money.format(
                                                ((l['unit_price'] ?? 0) as num)
                                                        .toDouble() *
                                                    ((l['quantity'] ?? 1)
                                                            as num)
                                                        .toDouble(),
                                              ),
                                              style: GoogleFonts.poppins(
                                                fontSize: 13,
                                                color: GlassLiquidTheme
                                                    .textTertiary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const Divider(),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Total',
                                    style: GoogleFonts.poppins(
                                      fontWeight: FontWeight.w600,
                                      color: GlassLiquidTheme.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    money.format(_total),
                                    style: GoogleFonts.poppins(
                                      fontWeight: FontWeight.w600,
                                      color: GlassLiquidTheme.textPrimary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(
                                height: GlassLiquidTheme.spacingMedium,
                              ),
                              GlassButton(
                                onPressed: _send,
                                child: const Text('Send to kitchen'),
                              ),
                              const SizedBox(
                                height: GlassLiquidTheme.spacingSmall,
                              ),
                              GlassSegmented<String>(
                                selected: _method,
                                options: const [
                                  ('cash', 'Cash', Icons.payments),
                                  ('mobile', 'Mobile', Icons.phone_android),
                                  ('bank', 'Bank', Icons.account_balance),
                                ],
                                onChanged: (v) =>
                                    setState(() => _method = v),
                              ),
                              const SizedBox(
                                height: GlassLiquidTheme.spacingSmall,
                              ),
                              GlassButton(
                                onPressed: _settle,
                                child: const Text('Settle bill'),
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

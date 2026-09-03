import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/restaurant_manager_database.dart';

/// The kitchen display.
///
/// This is the one screen in Restaurant Management that the shared till shell
/// does not fit, and the reason this product was built last. A kitchen is read
/// from a few metres away by someone holding a pan: tickets as large cards in a
/// grid, big type, one tap per line, and no sidebar competing for the width.
///
/// It still lives inside [PosShell] rather than as a second window, so a
/// single-screen kitchen works. A pass-through kitchen with its own monitor
/// wants this on a second display, which is a window-management change and not
/// a rewrite of this screen.
class KitchenScreen extends StatefulWidget {
  const KitchenScreen({super.key});

  @override
  State<KitchenScreen> createState() => _KitchenScreenState();
}

class _KitchenScreenState extends State<KitchenScreen> {
  final _db = RestaurantDatabase.instance;

  /// How often the pass re-reads the queue.
  ///
  /// A kitchen display that only refreshes when somebody presses a button is
  /// not a kitchen display: the waiter sends a ticket at the terminal and the
  /// kitchen learns about it whenever a cook next happens to touch the screen,
  /// which during a rush is never. Short enough that a ticket appears while
  /// the waiter is still walking away from the table; a local SQLite read, so
  /// the cost of asking is nil.
  static const _refreshEvery = Duration(seconds: 3);

  List<Map<String, Object?>> _queue = const [];
  final Map<int, List<Map<String, Object?>>> _lines = {};
  bool _loading = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(_refreshEvery, (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final queue = await _db.kitchenQueue();
    _lines.clear();
    for (final o in queue) {
      _lines[o['id'] as int] = await _db.linesOf(o['id'] as int);
    }
    if (!mounted) return;
    setState(() {
      _queue = queue;
      _loading = false;
    });
  }

  /// Hand a finished ticket to the waiter, which takes it off this screen.
  Future<void> _serve(int orderId) async {
    try {
      await _db.markServed(orderId);
    } on ArgumentError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message.toString())));
      return;
    }
    await _load();
  }

  Future<void> _advance(Map<String, Object?> line) async {
    // cooking -> done. One tap, because the alternative during a rush is not
    // tapping at all.
    final next = line['state'] == 'done' ? 'cooking' : 'done';
    await _db.setLineState(line['id'] as int, next);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final since = DateFormat('HH:mm');

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.local_fire_department,
        title: 'Kitchen',
        pill: '${_queue.length} tickets',
        actions: [
          GlassActionButton(
            icon: Icons.refresh,
            label: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _queue.isEmpty
          ? const GlassEmptyState(
              icon: Icons.restaurant_outlined,
              title: 'Nothing on',
              subtitle: 'Tickets appear here the moment they are sent.',
            )
          : GridView.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 320,
                childAspectRatio: 0.85,
                mainAxisSpacing: GlassLiquidTheme.spacingMedium,
                crossAxisSpacing: GlassLiquidTheme.spacingMedium,
              ),
              itemCount: _queue.length,
              itemBuilder: (context, i) {
                final o = _queue[i];
                final lines = _lines[o['id'] as int] ?? const [];
                final ready = o['status'] == 'ready';

                return GlassPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              (o['ticket_no'] ?? '') as String,
                              style: GoogleFonts.poppins(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: ready
                                    ? GlassLiquidTheme.success
                                    : GlassLiquidTheme.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            since.format(
                              DateTime.tryParse(
                                    (o['opened_at'] ?? '') as String,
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
                      Text(
                        '${o['table_label'] ?? RestaurantDatabase.kindLabel((o['kind'] ?? '') as String)}',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: GlassLiquidTheme.textTertiary,
                        ),
                      ),
                      const SizedBox(height: GlassLiquidTheme.spacingSmall),
                      Expanded(
                        child: ListView(
                          children: [
                            for (final l in lines)
                              InkWell(
                                onTap: () => _advance(l),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        l['state'] == 'done'
                                            ? Icons.check_circle
                                            : Icons.radio_button_unchecked,
                                        size: 18,
                                        color: l['state'] == 'done'
                                            ? GlassLiquidTheme.success
                                            : GlassLiquidTheme.textTertiary,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '${((l['quantity'] ?? 1) as num).toStringAsFixed(0)}× ${l['name']}',
                                              style: GoogleFonts.poppins(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w500,
                                                decoration:
                                                    l['state'] == 'done'
                                                    ? TextDecoration.lineThrough
                                                    : null,
                                                color: GlassLiquidTheme
                                                    .textPrimary,
                                              ),
                                            ),
                                            if ((l['note'] as String?)
                                                    ?.isNotEmpty ==
                                                true)
                                              Text(
                                                l['note'] as String,
                                                style: GoogleFonts.poppins(
                                                  fontSize: 12,
                                                  color: GlassLiquidTheme
                                                      .warning,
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
                      ),
                      if (ready) ...[
                        Text(
                          'READY',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.poppins(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 2,
                            color: GlassLiquidTheme.success,
                          ),
                        ),
                        const SizedBox(height: GlassLiquidTheme.spacingSmall),
                        // Clears the ticket off this screen. Without it the
                        // pass fills up with food that already went out.
                        GlassButton(
                          onPressed: () => _serve(o['id'] as int),
                          child: const Text('Handed to waiter'),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/forex_terminal_database.dart';
import '../instruments.dart';

/// Closed trades, and what they added up to.
///
/// This is the screen a trader actually lives in after the fact, and the only
/// one whose numbers are real: an open position is an opinion, a closed one
/// is money. Practice trades are shown alongside real ones but counted
/// separately, because a total that mixes them is a total that flatters.
class JournalScreen extends StatefulWidget {
  const JournalScreen({super.key});

  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<JournalScreen> {
  final _money = NumberFormat('#,##0.00');
  final _when = DateFormat('dd MMM HH:mm');

  List<Map<String, Object?>> _trades = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await ForexDatabase.instance.journal();
    if (mounted) {
      setState(() {
        _trades = rows;
        _loading = false;
      });
    }
  }

  double _sum(bool demo) => _trades
      .where((t) => (t['is_demo'] == 1) == demo)
      .fold<double>(0, (a, t) => a + ((t['net'] as num?) ?? 0).toDouble());

  int _count(bool demo) =>
      _trades.where((t) => (t['is_demo'] == 1) == demo).length;

  /// Of the trades that were closed, how many made money. Stated as a plain
  /// count rather than a percentage when there are very few: "2 of 3" is
  /// honest where "67%" invites a conclusion the sample cannot carry.
  int _winners(bool demo) => _trades
      .where((t) => (t['is_demo'] == 1) == demo)
      .where((t) => ((t['net'] as num?) ?? 0) > 0)
      .length;

  @override
  Widget build(BuildContext context) {
    final real = _sum(false);
    final practice = _sum(true);

    return GlassScreen(
      header: GlassHeader(
        icon: Icons.book_rounded,
        title: 'Journal',
        pill: '${_trades.length} closed',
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
          Row(
            children: [
              Expanded(
                child: GlassStatCard(
                  title: 'Realised, live',
                  value: _money.format(real),
                  icon: Icons.account_balance_wallet_outlined,
                  color: real >= 0
                      ? GlassLiquidTheme.accentGreen
                      : GlassLiquidTheme.accentRed,
                  badge: '${_winners(false)} of ${_count(false)} up',
                ),
              ),
              const SizedBox(width: GlassLiquidTheme.spacingMedium),
              Expanded(
                child: GlassStatCard(
                  title: 'Realised, practice',
                  value: _money.format(practice),
                  icon: Icons.science_outlined,
                  color: GlassLiquidTheme.textTertiary,
                  badge: '${_winners(true)} of ${_count(true)} up',
                ),
              ),
            ],
          ),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          Expanded(
            child: GlassPanel(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _trades.isEmpty
                  ? const GlassEmptyState(
                      icon: Icons.book_outlined,
                      title: 'No closed trades yet',
                      subtitle:
                          'A position becomes a journal entry when it '
                          'is closed.',
                    )
                  : ListView.builder(
                      itemCount: _trades.length,
                      itemBuilder: (_, i) {
                        final t = _trades[i];
                        final net = ((t['net'] as num?) ?? 0).toDouble();
                        final demo = t['is_demo'] == 1;
                        return ListTile(
                          dense: true,
                          title: Text(
                            '${t['side']} ${t['size']} '
                            '${symbolLabel('${t['symbol']}')}',
                            style: const TextStyle(fontSize: 13),
                          ),
                          subtitle: Text(
                            'in ${t['entry']}  out ${t['exit']}  ·  '
                            '${_when.format(DateTime.parse(t['closed_at'] as String))}'
                            '${demo ? '  ·  practice' : ''}',
                            style: TextStyle(
                              fontSize: 11,
                              color: GlassLiquidTheme.textTertiary,
                            ),
                          ),
                          trailing: Text(
                            _money.format(net),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              color: demo
                                  ? GlassLiquidTheme.textTertiary
                                  : net >= 0
                                  ? GlassLiquidTheme.accentGreen
                                  : GlassLiquidTheme.accentRed,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

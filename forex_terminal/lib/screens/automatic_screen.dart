import 'package:flutter/material.dart';
import 'package:theye_ui/theye_ui.dart';
import '../trading/automatic.dart';
import '../trading/desk.dart';
import '../trading/scalping.dart';

class AutomaticScreen extends StatefulWidget {
  const AutomaticScreen({super.key});
  @override
  State<AutomaticScreen> createState() => _AutomaticScreenState();
}

class _AutomaticScreenState extends State<AutomaticScreen> {
  final _stake = TextEditingController(text: '1');
  String _symbol = 'frxEURUSD';
  ScalpStrategy _strategy = ScalpStrategy.trendCross;
  bool _starting = false;
  AutomaticTrader get auto => AutomaticTrader.instance;
  @override
  void dispose() {
    _stake.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final account = TradingDesk.instance.account;
    var confirmed = false;
    if (account != null && !account.isDemo) {
      final text = TextEditingController();
      confirmed =
          await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Start automatic LIVE orders?'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Account ${account.accountId}. Each signal can send a real-money five-minute contract with stake ${_stake.text} ${account.currency}. Losses are possible. Stop prevents new entries but cannot cancel an order already sent.',
                  ),
                  TextField(
                    controller: text,
                    decoration: const InputDecoration(
                      labelText: 'Type LIVE to confirm',
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () =>
                      Navigator.pop(context, text.text.trim() == 'LIVE'),
                  child: const Text('Confirm LIVE'),
                ),
              ],
            ),
          ) ??
          false;
      text.dispose();
      if (!confirmed || !mounted) return;
    }
    setState(() => _starting = true);
    try {
      final error = await auto.start(
        instrument: _symbol,
        setup: _strategy,
        amount: double.tryParse(_stake.text) ?? 0,
        liveConfirmed: confirmed,
      );
      if (error != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error), duration: const Duration(seconds: 8)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not start: $e')));
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: auto,
    builder: (context, _) {
      final account = TradingDesk.instance.account;
      final locked = auto.running || auto.busy || _starting;
      return GlassScreen(
        header: GlassHeader(
          icon: Icons.auto_graph,
          title: 'Automatic trading',
          pill: auto.running
              ? (account?.isDemo == true ? 'DEMO RUNNING' : 'LIVE RUNNING')
              : 'Stopped',
        ),
        child: SingleChildScrollView(
          child: GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  account == null
                      ? 'Connect a Deriv account under Account first.'
                      : '${account.isDemo ? 'DEMO — virtual funds' : 'LIVE — real money'} • ${account.accountId}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Experimental entry rules, not proven profitable. Checks completed one-minute candles and buys five-minute Rise/Fall contracts. At most one open account position, no automatic restart, and no martingale.',
                ),
                const SizedBox(height: 20),
                DropdownButtonFormField<String>(
                  initialValue: _symbol,
                  decoration: const InputDecoration(labelText: 'Instrument'),
                  items: const [
                    DropdownMenuItem(
                      value: 'frxEURUSD',
                      child: Text('EUR/USD'),
                    ),
                    DropdownMenuItem(
                      value: 'frxGBPUSD',
                      child: Text('GBP/USD'),
                    ),
                  ],
                  onChanged: locked
                      ? null
                      : (v) => setState(() => _symbol = v!),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<ScalpStrategy>(
                  initialValue: _strategy,
                  decoration: const InputDecoration(
                    labelText: 'Entry condition',
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: ScalpStrategy.trendCross,
                      child: Text('EMA 5/20 cross with EMA 200 trend'),
                    ),
                    DropdownMenuItem(
                      value: ScalpStrategy.rsiRecovery,
                      child: Text('RSI 14 recovery with EMA 200 trend'),
                    ),
                  ],
                  onChanged: locked
                      ? null
                      : (v) => setState(() => _strategy = v!),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _stake,
                  enabled: !locked,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Stake per contract, account currency',
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Additional controls: maximum 20 automatic orders/day; 2% daily loss budget; the Risk screen limits still apply. Live automation also requires explicit live arming and 200 broker-verified demo trades profitable overall. A small real balance may not support the broker minimum stake within your risk limit.',
                ),
                const SizedBox(height: 20),
                Text(
                  auto.status,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed: locked ? null : _start,
                      icon: const Icon(Icons.play_arrow),
                      label: Text(
                        _starting ? 'Checking…' : 'Start automatic trading',
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: auto.running ? () => auto.stop() : null,
                      icon: const Icon(Icons.stop),
                      label: const Text('Stop new entries'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Open contracts remain at Deriv when you stop or close the app. Use Positions to inspect them. Uncertain execution pauses automation for manual reconciliation. Reconcile broker statements after each demo session.',
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

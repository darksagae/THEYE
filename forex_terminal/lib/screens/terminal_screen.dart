import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../brokers/broker.dart';
import '../trading/desk.dart';
import '../widgets/candle_chart.dart';

/// Where the trading happens: what to watch, what it is doing, and the ticket.
class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key});

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  /// The pairs a Ugandan desk is most likely to want, and the ones the probe
  /// confirmed Deriv answers for. Replaced by the broker's own offering the
  /// moment an authorised account arrives.
  static const _default = <String, String>{
    'frxEURUSD': 'EUR/USD',
    'frxGBPUSD': 'GBP/USD',
    'frxUSDJPY': 'USD/JPY',
    'frxUSDCHF': 'USD/CHF',
    'frxAUDUSD': 'AUD/USD',
  };

  final _size = TextEditingController(text: '1');
  final _money = NumberFormat('#,##0.00');

  String _symbol = 'frxEURUSD';
  Granularity _granularity = Granularity.m5;
  List<Candle> _candles = const [];
  Tick? _last;
  StreamSubscription<Tick>? _ticks;
  bool _loading = true;
  String? _trouble;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _open(_symbol);
  }

  @override
  void dispose() {
    _ticks?.cancel();
    _size.dispose();
    super.dispose();
  }

  int get _digits => _symbol.contains('JPY') ? 3 : 5;

  Future<void> _open(String symbol) async {
    await _ticks?.cancel();
    setState(() {
      _symbol = symbol;
      _loading = true;
      _trouble = null;
      _candles = const [];
      _last = null;
    });

    try {
      final bars = await TradingDesk.instance.candles(
        symbol,
        _granularity,
        count: 120,
      );
      if (!mounted) return;
      setState(() {
        _candles = bars;
        _loading = false;
        // An empty answer is not an error, but it is worth saying: it means
        // the cache is empty too, so there is genuinely nothing to draw.
        _trouble = bars.isEmpty ? 'No prices for this pair yet.' : null;
      });
    } on BrokerException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _trouble = e.toString();
      });
    }

    _ticks = TradingDesk.instance
        .ticks(symbol)
        .listen(
          (t) {
            if (mounted) setState(() => _last = t);
          },
          onError: (Object e) {
            if (mounted) setState(() => _trouble = '$e');
          },
        );
  }

  Future<void> _send(Side side) async {
    final size = double.tryParse(_size.text.trim());
    if (size == null) {
      _say('That size is not a number.', bad: true);
      return;
    }
    setState(() => _sending = true);
    final ack = await TradingDesk.instance.place(
      OrderRequest(symbol: _symbol, side: side, size: size),
    );
    if (!mounted) return;
    setState(() => _sending = false);

    // A refusal is shown in full and left on screen longer. It is the more
    // important of the two outcomes: a fill speaks for itself in Positions,
    // whereas a refusal is the only place the reason ever appears.
    _say(
      ack.accepted
          ? '${side.label} $size $_symbol at ${ack.price}'
          : ack.error ?? 'Refused.',
      bad: !ack.accepted,
    );
  }

  void _say(String message, {bool bad = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: Duration(seconds: bad ? 8 : 3),
        backgroundColor: bad ? GlassLiquidTheme.accentRed : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final desk = TradingDesk.isConfigured ? TradingDesk.instance : null;
    final account = desk?.account;

    return ScreenShortcuts(
      actions: [
        PosAction(
          activator: const SingleActivator(
            LogicalKeyboardKey.keyB,
            control: true,
          ),
          label: 'Buy',
          onInvoke: account == null ? null : () => _send(Side.buy),
        ),
        PosAction(
          activator: const SingleActivator(
            LogicalKeyboardKey.keyS,
            control: true,
          ),
          label: 'Sell',
          onInvoke: account == null ? null : () => _send(Side.sell),
        ),
        PosAction(
          activator: const SingleActivator(
            LogicalKeyboardKey.keyK,
            control: true,
            shift: true,
          ),
          label: 'Close everything',
          onInvoke: _panic,
        ),
      ],
      child: GlassScreen(
        header: GlassHeader(
          icon: Icons.candlestick_chart_rounded,
          title: 'Terminal',
          pill: account == null
              ? 'No account'
              : account.isDemo
              ? 'PRACTICE ${account.accountId}'
              : 'LIVE ${account.accountId}',
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 210, child: _watchlist()),
            const SizedBox(width: GlassLiquidTheme.spacingMedium),
            Expanded(child: _chart()),
            const SizedBox(width: GlassLiquidTheme.spacingMedium),
            SizedBox(width: 260, child: _ticket(account)),
          ],
        ),
      ),
    );
  }

  Widget _watchlist() => GlassPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Watchlist',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ListView(
            children: [
              for (final e in _default.entries)
                _WatchRow(
                  label: e.value,
                  price: e.key == _symbol && _last != null
                      ? _last!.quote.toStringAsFixed(_digits)
                      : null,
                  selected: e.key == _symbol,
                  onTap: () => _open(e.key),
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _chart() => GlassPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              _default[_symbol] ?? _symbol,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: GlassLiquidTheme.textPrimary,
              ),
            ),
            const SizedBox(width: 12),
            if (_last != null)
              Text(
                _last!.quote.toStringAsFixed(_digits),
                style: TextStyle(
                  fontSize: 17,
                  color: GlassLiquidTheme.accentBlue,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            const Spacer(),
            for (final g in Granularity.values)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: _Chip(
                  label: g.label,
                  selected: g == _granularity,
                  onTap: () {
                    setState(() => _granularity = g);
                    _open(_symbol);
                  },
                ),
              ),
          ],
        ),
        if (_trouble != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _trouble!,
              style: TextStyle(fontSize: 12, color: GlassLiquidTheme.accentRed),
            ),
          ),
        const SizedBox(height: 10),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : CandleChart(
                  candles: _candles,
                  live: _last?.quote,
                  digits: _digits,
                ),
        ),
      ],
    ),
  );

  Widget _ticket(AccountSnapshot? account) => GlassPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Order',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _size,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Size',
            helperText: account == null ? null : 'in ${account.currency}',
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 14),
        // Two buttons rather than a side selector and one button. A trader
        // reaching for "sell" should not be able to arrive there by leaving a
        // dropdown where it was.
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _sending || account == null
                    ? null
                    : () => _send(Side.buy),
                icon: const Icon(Icons.trending_up, size: 18),
                label: const Text('Buy'),
                style: FilledButton.styleFrom(
                  backgroundColor: GlassLiquidTheme.accentGreen,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: _sending || account == null
                    ? null
                    : () => _send(Side.sell),
                icon: const Icon(Icons.trending_down, size: 18),
                label: const Text('Sell'),
                style: FilledButton.styleFrom(
                  backgroundColor: GlassLiquidTheme.accentRed,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          account == null
              ? 'Attach an account under Account before trading.'
              : account.isDemo
              ? 'Practice money. Nothing here reaches a market.'
              : 'LIVE. Orders spend real money.',
          style: TextStyle(
            fontSize: 11,
            color: account != null && !account.isDemo
                ? GlassLiquidTheme.accentRed
                : GlassLiquidTheme.textTertiary,
            fontWeight: account != null && !account.isDemo
                ? FontWeight.bold
                : FontWeight.normal,
          ),
        ),
        const Spacer(),
        if (account != null) ...[
          const Divider(),
          _Line(
            'Balance',
            '${_money.format(account.balance)} '
                '${account.currency}',
          ),
          if (account.equity != null)
            _Line(
              'Equity',
              '${_money.format(account.equity)} '
                  '${account.currency}',
            ),
        ],
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _panic,
          icon: const Icon(Icons.dangerous_outlined, size: 18),
          label: const Text('Close everything'),
          style: OutlinedButton.styleFrom(
            foregroundColor: GlassLiquidTheme.accentRed,
          ),
        ),
      ],
    ),
  );

  Future<void> _panic() async {
    final closed = await TradingDesk.instance.closeEverything();
    if (mounted) _say('Closed $closed position${closed == 1 ? '' : 's'}.');
  }
}

class _WatchRow extends StatelessWidget {
  const _WatchRow({
    required this.label,
    required this.selected,
    required this.onTap,
    this.price,
  });

  final String label;
  final String? price;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? GlassLiquidTheme.accentBlue.withValues(alpha: 0.14)
              : null,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                  color: GlassLiquidTheme.textPrimary,
                ),
              ),
            ),
            Text(
              price ?? '·',
              style: TextStyle(
                fontSize: 12,
                color: GlassLiquidTheme.textTertiary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(6),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        color: selected
            ? GlassLiquidTheme.accentBlue.withValues(alpha: 0.18)
            : null,
        border: Border.all(
          color: GlassLiquidTheme.textTertiary.withValues(alpha: 0.3),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          color: selected
              ? GlassLiquidTheme.accentBlue
              : GlassLiquidTheme.textSecondary,
        ),
      ),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 12, color: GlassLiquidTheme.textTertiary),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            color: GlassLiquidTheme.textPrimary,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}

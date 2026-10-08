import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../brokers/broker.dart';
import '../db/forex_terminal_database.dart';
import '../instruments.dart';
import '../strategies/runner.dart';
import '../trading/desk.dart';
import '../widgets/candle_chart.dart';
import '../widgets/watchlist_panel.dart';

/// Where the trading happens: what to watch, what it is doing, and the ticket.
class TerminalScreen extends StatefulWidget {
  const TerminalScreen({super.key});

  @override
  State<TerminalScreen> createState() => _TerminalScreenState();
}

class _TerminalScreenState extends State<TerminalScreen> {
  final _size = TextEditingController(text: '1');
  final _money = NumberFormat('#,##0.00');

  /// The broker's offering, read from the instruments table rather than
  /// compiled in. The screen used to render a hardcoded map of five pairs
  /// while this table held everything the account could trade and nothing ever
  /// read it — so an account offering eighty symbols still showed five.
  List<InstrumentInfo> _instruments = const [];
  Set<String> _watched = const {};

  /// Chart-only. The watchlist and the order ticket step aside so the candles
  /// get the whole window.
  ///
  /// The same F11 as the restaurant's Order Terminal, meaning the same thing:
  /// give the middle of the screen everything. Reading a chart is the one
  /// thing in this product that is genuinely better bigger, and a 1280px
  /// window spends 550 of those pixels on two side panels.
  bool _focus = false;

  String _symbol = '';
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
    _loadInstruments();
  }

  /// Read the offering, then open whatever the desk is watching.
  Future<void> _loadInstruments() async {
    final db = ForexDatabase.instance;
    var all = await db.allInstruments();

    // Nothing stored yet -- a fresh install that has never connected. Ask the
    // broker directly rather than showing an empty terminal; a broker with no
    // account attached refuses, which is the empty state's whole point.
    if (all.isEmpty && TradingDesk.isConfigured) {
      try {
        final offered = await TradingDesk.instance.broker.instruments();
        if (offered.isNotEmpty) {
          await db.saveInstruments(offered);
          for (final i in offered) {
            await db.watch(i.symbol);
          }
          all = await db.allInstruments();
        }
      } on BrokerException {
        // Expected with no account. The panel says how to fix it.
      }
    }

    final watched = (await db.watchlist()).map((i) => i.symbol).toSet();
    if (!mounted) return;
    setState(() {
      _instruments = all;
      _watched = watched;
    });

    if (all.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    await _open(pickOpening(all, watched).symbol);
  }

  Future<void> _star(String symbol, bool watch) async {
    await ForexDatabase.instance.watch(symbol, watched: watch);
    final watched = (await ForexDatabase.instance.watchlist())
        .map((i) => i.symbol)
        .toSet();
    if (mounted) setState(() => _watched = watched);
  }

  @override
  void dispose() {
    _ticks?.cancel();
    _size.dispose();
    super.dispose();
  }

  int get _digits => digitsFor(_symbol, info: _info);

  InstrumentInfo? get _info {
    for (final i in _instruments) {
      if (i.symbol == _symbol) return i;
    }
    return null;
  }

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
    final desk = TradingDesk.instance;
    var request = OrderRequest(symbol: _symbol, side: side, size: size);

    // Priced first, through the same rules as the order itself, so nobody is
    // shown a payout for something the desk would then refuse.
    final priced = await desk.quote(request);
    if (!mounted) return;
    final quote = priced.quote;
    if (quote == null) {
      setState(() => _sending = false);
      _say(priced.refusal ?? 'Refused.', bad: true);
      return;
    }

    // A fixed payout is the case that needs saying out loud: all of the stake
    // is gone if wrong, and being right half the time is not enough.
    if (quote.payout != null) {
      final go = await _confirm(side, quote);
      if (!mounted) return;
      if (go != true) {
        setState(() => _sending = false);
        return;
      }
      request = request.withMinPayout(quote.payout);
    }

    final ack = await desk.place(request);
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

  Future<bool?> _confirm(Side side, Quote q) {
    final c = q.currency;
    final breakEven = q.breakEvenWinRate;
    Widget row(String label, String value, {Color? colour}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            value,
            style: TextStyle(fontWeight: FontWeight.bold, color: colour),
          ),
        ],
      ),
    );
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${side.label} ${symbolLabel(_symbol)}'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(q.description),
              const SizedBox(height: 12),
              row('Stake', '$c ${_money.format(q.stake)}'),
              row('Pays if right', '$c ${_money.format(q.payout)}'),
              row(
                'Profit if right',
                '$c ${_money.format(q.profitIfRight)}',
                colour: GlassLiquidTheme.accentGreen,
              ),
              row(
                'Loss if wrong',
                '$c ${_money.format(q.stake)}',
                colour: GlassLiquidTheme.accentRed,
              ),
              if (breakEven != null) ...[
                const Divider(height: 20),
                row(
                  'Must win to break even',
                  '${(breakEven * 100).toStringAsFixed(1)}%',
                ),
                const SizedBox(height: 6),
                Text(
                  'Right half the time loses money on this contract. '
                  'Only a method that wins more often than this over '
                  'hundreds of trades makes anything.',
                  style: TextStyle(
                    fontSize: 12,
                    color: GlassLiquidTheme.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('${side.label} for $c ${_money.format(q.stake)}'),
          ),
        ],
      ),
    );
  }

  /// Whether the ticket's number is a stake rather than a size.
  bool get _stakes =>
      TradingDesk.isConfigured && TradingDesk.instance.broker.sizeIsStake;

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
          activator: const SingleActivator(LogicalKeyboardKey.f11),
          label: _focus ? 'Show panels' : 'Full-screen chart',
          onInvoke: () => setState(() => _focus = !_focus),
        ),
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
          // The key bar prints F11 either way, but somebody who reached for
          // the mouse should not have to learn a key to get the panels back.
          actions: [
            GlassActionButton(
              icon: _focus ? Icons.close_fullscreen : Icons.open_in_full,
              label: _focus ? 'Show panels' : 'Full screen',
              onPressed: () => setState(() => _focus = !_focus),
            ),
          ],
          pill: account == null
              ? 'No account'
              : account.isDemo
              ? 'PRACTICE ${account.accountId}'
              : 'LIVE ${account.accountId}',
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!_focus)
              SizedBox(
                width: 232,
                child: WatchlistPanel(
                  instruments: _instruments,
                  watched: _watched,
                  selected: _symbol,
                  onPick: _open,
                  onStar: _star,
                  priceFor: (s) => s == _symbol && _last != null
                      ? _last!.quote.toStringAsFixed(_digits)
                      : null,
                ),
              ),
            if (!_focus) const SizedBox(width: GlassLiquidTheme.spacingMedium),
            Expanded(child: _chart()),
            if (!_focus) ...[
              const SizedBox(width: GlassLiquidTheme.spacingMedium),
              SizedBox(width: 260, child: _ticket(account)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chart() => GlassPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A Wrap, not a Row. As a Row this was symbol + price + Spacer + six
        // chips with no bound on its width, so at 1280px the 4h and 1d chips
        // overflowed the panel and painted on top of the order ticket next to
        // it. Wrapping puts them on a second line instead.
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text(
              symbolLabel(_symbol, brokerName: _info?.displayName),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: GlassLiquidTheme.textPrimary,
              ),
            ),
            if (_last != null)
              Text(
                _last!.quote.toStringAsFixed(_digits),
                style: TextStyle(
                  fontSize: 17,
                  color: GlassLiquidTheme.accentBlue,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            Wrap(
              spacing: 4,
              children: [
                for (final g in Granularity.values)
                  _Chip(
                    label: g.label,
                    selected: g == _granularity,
                    onTap: () {
                      setState(() => _granularity = g);
                      _open(_symbol);
                    },
                  ),
              ],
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
            labelText: _stakes ? 'Stake' : 'Size',
            helperText: account == null
                ? null
                : _stakes
                ? 'in ${account.currency} — all of it lost if wrong'
                : 'in ${account.currency}',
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
        // A strategy buying in the background is the thing a trader at this
        // ticket most needs to know about, and to be able to stop from here.
        ListenableBuilder(
          listenable: StrategyRunner.instance,
          builder: (context, _) {
            final runner = StrategyRunner.instance;
            final spec = runner.spec;
            if (runner.isIdle || spec == null) return const SizedBox.shrink();
            final stopping = runner.state == RunState.stopping;
            return Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  Icon(
                    Icons.smart_toy_outlined,
                    size: 16,
                    color: GlassLiquidTheme.accentOrange,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${spec.name} ${stopping ? 'is stopping' : 'is running'}',
                      style: TextStyle(
                        fontSize: 12,
                        color: GlassLiquidTheme.accentOrange,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => runner.stop(),
                    child: Text(stopping ? 'Stop waiting' : 'Stop'),
                  ),
                ],
              ),
            );
          },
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

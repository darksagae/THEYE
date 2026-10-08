import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../brokers/broker.dart';
import '../db/forex_terminal_database.dart';
import '../instruments.dart';
import '../strategies/catalog.dart';
import '../strategies/ladder_limits.dart';
import '../strategies/runner.dart';
import '../strategies/stake_rule.dart';
import '../strategies/strategy.dart';
import '../trading/desk.dart';

/// The strategies this desk has tested, side by side, and the one running.
///
/// Every strategy is shown with what its testing found, the ones that lost
/// included, and with the desk's own record of it beside those figures. A
/// list of only the promising ones would make every entry look promising.
///
/// Starting one is always a person pressing Start, after being shown the
/// payout, the break-even rate and where their limits will stop it. Nothing
/// here can buy what the order ticket could not: the runner sends every
/// order through the same desk, and the first refusal stops it.
class StrategiesScreen extends StatefulWidget {
  const StrategiesScreen({super.key, this.runner});

  /// For tests. The app uses [StrategyRunner.instance].
  final StrategyRunner? runner;

  @override
  State<StrategiesScreen> createState() => _StrategiesScreenState();
}

class _StrategiesScreenState extends State<StrategiesScreen> {
  StrategyRunner get _runner => widget.runner ?? StrategyRunner.instance;

  StrategySpec _selected = strategyCatalog.first;
  final Map<String, StrategySettings> _settings = {};
  RiskLimits _limits = const RiskLimits();
  TrackRecord? _practice;
  TrackRecord? _live;
  bool _loading = true;
  bool _busy = false;
  RunState? _lastState;

  final _base = TextEditingController();
  final _add = TextEditingController();
  final _reset = TextEditingController();
  final _target = TextEditingController();

  @override
  void initState() {
    super.initState();
    _runner.addListener(_onRunner);
    _load();
  }

  @override
  void dispose() {
    _runner.removeListener(_onRunner);
    _base.dispose();
    _add.dispose();
    _reset.dispose();
    _target.dispose();
    super.dispose();
  }

  void _onRunner() {
    if (!mounted) return;
    final state = _runner.state;
    if (state != _lastState) {
      // A session that has just ended has just changed the record too.
      _lastState = state;
      unawaited(_loadRecord());
    }
    setState(() {});
  }

  Future<void> _load() async {
    final db = ForexDatabase.instance;
    final saved = await db.strategySettings();
    final limits = await db.limits();
    for (final s in strategyCatalog) {
      _settings[s.id] = StrategySettings.decode(saved.params[s.id], s);
    }
    final running = _runner.isIdle ? null : _runner.spec;
    if (!mounted) return;
    setState(() {
      _limits = limits;
      _selected = running ?? strategyById(saved.active) ?? _selected;
      _lastState = _runner.state;
      _loading = false;
    });
    _fill();
    await _loadRecord();
  }

  Future<void> _loadRecord() async {
    final db = ForexDatabase.instance;
    final id = _selected.id;
    final practice = await db.trackRecord(demo: true, strategy: id);
    final live = await db.trackRecord(demo: false, strategy: id);
    // The limits change under Risk while this tab is kept alive.
    final limits = await db.limits();
    if (!mounted || _selected.id != id) return;
    setState(() {
      _practice = practice;
      _live = live;
      _limits = limits;
    });
  }

  StrategySettings get _current =>
      _settings[_selected.id] ?? StrategySettings.defaults(_selected);

  void _select(StrategySpec spec) {
    if (spec.id == _selected.id) return;
    setState(() {
      _selected = spec;
      _practice = null;
      _live = null;
    });
    _fill();
    unawaited(_loadRecord());
  }

  void _fill() {
    final s = _current.stake;
    _base.text = _plain(s.base);
    _add.text = _plain(s.addOnLoss);
    _reset.text = s.resetAtLoss == null ? '' : _plain(s.resetAtLoss!);
    _target.text = s.target == null ? '' : _plain(s.target!);
  }

  /// The stake fields as a rule, or null if they do not read as one.
  StakeRule? _typedStake() {
    double? opt(TextEditingController c) {
      final t = c.text.trim();
      return t.isEmpty ? null : double.tryParse(t);
    }

    final base = double.tryParse(_base.text.trim());
    if (base == null || base <= 0) return null;
    final raises = _selected.cadence == Cadence.backToBack;
    final add = raises ? double.tryParse(_add.text.trim()) ?? -1 : 0.0;
    if (add < 0) return null;
    final reset = raises ? opt(_reset) : null;
    final target = opt(_target);
    if ((_reset.text.trim().isNotEmpty && raises && reset == null) ||
        (_target.text.trim().isNotEmpty && target == null)) {
      return null;
    }
    return StakeRule(
      base: cents(base),
      addOnLoss: add,
      resetAtLoss: reset,
      target: target == null || target <= 0 ? null : target,
    );
  }

  Future<void> _save(StrategySettings next, {bool? active}) async {
    _settings[_selected.id] = next;
    await ForexDatabase.instance.saveStrategy(
      _selected.id,
      next.encode(),
      active: active,
      operator: _operator,
    );
    if (mounted) setState(() {});
  }

  /// Save what is typed. Null if it was saved; otherwise what is wrong.
  Future<String?> _saveTyped() async {
    final stake = _typedStake();
    if (stake == null) {
      return 'The stakes must be numbers, and the first stake more than '
          'nothing.';
    }
    await _save(_current.copyWith(stake: stake));
    return null;
  }

  Future<void> _restoreTested() async {
    await _save(StrategySettings.defaults(_selected));
    _fill();
    _say('Back to the settings it was tested with.');
  }

  String get _operator {
    final who = Session.instance.username;
    return who.isEmpty ? 'unknown' : who;
  }

  TradingDesk? get _desk =>
      TradingDesk.isConfigured ? TradingDesk.instance : null;

  bool get _sizeIsStake => _desk?.broker.sizeIsStake ?? true;

  bool get _runningThis => !_runner.isIdle && _runner.spec?.id == _selected.id;

  Future<void> _start() async {
    final problem = await _saveTyped();
    if (problem != null) {
      _say(problem, bad: true);
      return;
    }
    final desk = _desk;
    final account = desk?.account;
    if (desk == null || account == null) {
      _say('Attach an account under Account first.', bad: true);
      return;
    }
    final spec = _selected;
    final settings = _current;
    setState(() => _busy = true);
    try {
      // Priced first, through the desk's rules, so nobody is shown a payout
      // for an order the desk would refuse.
      final priced = await desk.quote(
        OrderRequest(
          symbol: settings.symbols.first,
          side: spec.alwaysSide ?? Side.buy,
          size: settings.stake.base,
          duration: settings.duration,
          strategy: spec.id,
        ),
      );
      if (!mounted) return;
      final quote = priced.quote;
      if (quote == null) {
        _say(priced.refusal ?? 'Refused.', bad: true);
        return;
      }
      final go = await _confirm(spec, settings, quote, account);
      if (go != true || !mounted) return;

      if (!_runner.isIdle) _runner.stop('Switched to ${spec.name}.');
      final payout = quote.payout;
      final refusal = await _runner.start(
        spec,
        settings,
        payoutRatio: payout == null || quote.stake <= 0
            ? null
            : payout / quote.stake,
      );
      if (refusal != null) {
        _say(refusal, bad: true);
        return;
      }
      await _save(settings, active: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool?> _confirm(
    StrategySpec spec,
    StrategySettings settings,
    Quote q,
    AccountSnapshot account,
  ) {
    final c = q.currency;
    final breakEven = q.breakEvenWinRate;
    final switching = !_runner.isIdle && _runner.spec?.id != spec.id;
    final ladder = settings.stake.raisesAfterLoss
        ? ladderAgainst(
            settings.stake,
            _limits,
            balance: account.balance,
            sizeIsStake: _sizeIsStake,
          )
        : null;
    final stop = ladder == null ? null : _firstRefused(ladder);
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
        title: Text('${switching ? 'Switch to' : 'Start'} ${spec.name}'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!account.isDemo) ...[
                  _Banner(
                    colour: GlassLiquidTheme.accentRed,
                    icon: Icons.warning_amber_rounded,
                    text:
                        'LIVE ACCOUNT ${account.accountId}. Every order this '
                        'strategy sends spends real money.',
                  ),
                  const SizedBox(height: 12),
                ],
                if (switching) ...[
                  Text(
                    '${_runner.spec!.name} stops first. A contract it has '
                    'already bought still ends and is filed under it.',
                  ),
                  const SizedBox(height: 12),
                ],
                Text(
                  '${q.description} on ${_symbol(settings.symbols.first)}'
                  '${settings.symbols.length > 1 ? ' (and ${settings.symbols.length - 1} more)' : ''}.',
                ),
                const SizedBox(height: 10),
                row(
                  settings.stake.raisesAfterLoss ? 'First stake' : 'Stake',
                  '$c ${_money(q.stake)}',
                ),
                if (q.payout != null)
                  row('Pays if right', '$c ${_money(q.payout!)}'),
                if (breakEven != null)
                  row(
                    'Must win to break even',
                    _pct(breakEven),
                    colour: GlassLiquidTheme.accentOrange,
                  ),
                if (settings.stake.hasTarget)
                  row(
                    'Stops at a session profit of',
                    '$c ${_money(settings.stake.target!)}',
                  ),
                const Divider(height: 22),
                _Banner(
                  colour: _standingColour(spec.standing),
                  icon: _standingIcon(spec.standing),
                  text: 'What testing found: ${spec.verdict}',
                ),
                if (ladder != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    'After each loss the stake rises: '
                    '${ladder.take(5).map((s) => _money(s.step.stake)).join(', ')}'
                    '${ladder.length > 5 ? ' … ${_money(ladder.last.step.stake)}' : ''}. ',
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _stopText(ladder, stop, c),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: stop == null
                          ? GlassLiquidTheme.accentRed
                          : GlassLiquidTheme.accentOrange,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'It runs until you stop it, it reaches its target, or the '
                  'desk refuses one of its orders. Every order goes through '
                  'the same limits as the order ticket.',
                  style: TextStyle(
                    fontSize: 12,
                    color: GlassLiquidTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: account.isDemo
                ? null
                : FilledButton.styleFrom(
                    backgroundColor: GlassLiquidTheme.accentRed,
                  ),
            child: Text(
              account.isDemo
                  ? 'Start on the practice account'
                  : 'Start with real money',
            ),
          ),
        ],
      ),
    );
  }

  void _say(String message, {bool bad = false}) {
    if (!mounted) return;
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
    if (_loading) return const Center(child: CircularProgressIndicator());
    final running = _runner.isIdle ? null : _runner.spec;
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.smart_toy_outlined,
        title: 'Strategies',
        pill: running == null
            ? 'Nothing running'
            : _runner.state == RunState.stopping
            ? '${running.name} stopping'
            : '${running.name} running',
        actions: [
          if (running != null)
            GlassActionButton(
              icon: Icons.stop_circle_outlined,
              label: _runner.state == RunState.stopping
                  ? 'Stop waiting'
                  : 'Stop ${running.name}',
              onPressed: () => _runner.stop(),
            ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 300, child: _list()),
          const SizedBox(width: GlassLiquidTheme.spacingMedium),
          Expanded(child: _detail()),
        ],
      ),
    );
  }

  Widget _list() => ListView(
    children: [
      for (final s in strategyCatalog)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _StrategyTile(
            key: ValueKey('strategy-${s.id}'),
            spec: s,
            selected: s.id == _selected.id,
            running: !_runner.isIdle && _runner.spec?.id == s.id,
            onTap: () => _select(s),
          ),
        ),
      Padding(
        padding: const EdgeInsets.all(6),
        child: Text(
          '"Ahead" and "Behind" mean beyond luck: more than two standard '
          'errors from break-even on contracts the rule was not chosen on. '
          'Nothing here is ahead yet.',
          style: TextStyle(fontSize: 11, color: GlassLiquidTheme.textTertiary),
        ),
      ),
    ],
  );

  Widget _detail() {
    final spec = _selected;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _summary(spec),
          if (_runner.spec?.id == spec.id && _runner.stats != null) ...[
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
            _session(),
          ],
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          _evidence(spec),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          _record(spec),
          const SizedBox(height: GlassLiquidTheme.spacingMedium),
          _settingsPanel(spec),
          if (_current.stake.raisesAfterLoss) ...[
            const SizedBox(height: GlassLiquidTheme.spacingMedium),
            _ladder(),
          ],
        ],
      ),
    );
  }

  Widget _summary(StrategySpec spec) {
    final other = !_runner.isIdle && _runner.spec?.id != spec.id
        ? _runner.spec
        : null;
    final account = _desk?.account;
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                spec.name,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: GlassLiquidTheme.textPrimary,
                ),
              ),
              GlassChip(
                label: spec.standing.label,
                color: _standingColour(spec.standing),
              ),
              GlassChip(
                label: spec.cadence == Cadence.backToBack
                    ? 'Back to back'
                    : 'On the bar close',
                color: GlassLiquidTheme.accentBlue,
              ),
            ],
          ),
          if (spec.source != null) ...[
            const SizedBox(height: 4),
            Text(
              spec.source!,
              style: TextStyle(
                fontSize: 12,
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Text(
            spec.summary,
            style: TextStyle(color: GlassLiquidTheme.textSecondary),
          ),
          const SizedBox(height: 10),
          for (final r in spec.rules)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '•  ',
                    style: TextStyle(color: GlassLiquidTheme.textTertiary),
                  ),
                  Expanded(
                    child: Text(
                      r,
                      style: TextStyle(
                        fontSize: 13,
                        color: GlassLiquidTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
          if (other != null) ...[
            Text(
              '${other.name} is running. Starting this one stops it first.',
              style: TextStyle(
                fontSize: 12,
                color: GlassLiquidTheme.accentOrange,
              ),
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (_runningThis)
                OutlinedButton.icon(
                  onPressed: () => _runner.stop(),
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  label: Text(
                    _runner.state == RunState.stopping
                        ? 'Stop waiting'
                        : 'Stop',
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: GlassLiquidTheme.accentRed,
                  ),
                )
              else
                FilledButton.icon(
                  onPressed: _busy || account == null ? null : _start,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: Text(
                    other != null ? 'Switch to this strategy' : 'Start',
                  ),
                ),
              Text(
                account == null
                    ? 'Attach an account under Account to run it.'
                    : account.isDemo
                    ? 'On the practice account ${account.accountId}.'
                    : 'LIVE account ${account.accountId}: real money.',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: account != null && !account.isDemo
                      ? FontWeight.bold
                      : FontWeight.normal,
                  color: account != null && !account.isDemo
                      ? GlassLiquidTheme.accentRed
                      : GlassLiquidTheme.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _session() {
    final s = _runner.stats!;
    final state = _runner.state;
    final settings = _runner.settings!;
    final ended = _runner.endedBecause;
    final colour = switch (state) {
      RunState.running => GlassLiquidTheme.accentGreen,
      RunState.stopping => GlassLiquidTheme.accentOrange,
      RunState.idle => GlassLiquidTheme.textTertiary,
    };
    final even = s.perStakeAverage;
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'This session',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: GlassLiquidTheme.textPrimary,
                ),
              ),
              GlassChip(
                label: switch (state) {
                  RunState.running => 'Running',
                  RunState.stopping => 'Stopping',
                  RunState.idle => 'Ended',
                },
                color: colour,
              ),
              Text(
                'since ${_clock(s.startedAt)} · ${settings.duration.label}',
                style: TextStyle(
                  fontSize: 12,
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
            ],
          ),
          if (state == RunState.idle && ended != null) ...[
            const SizedBox(height: 10),
            _Banner(
              colour: GlassLiquidTheme.accentOrange,
              icon: Icons.info_outline,
              text: 'Ended: $ended',
            ),
          ],
          if (state == RunState.stopping) ...[
            const SizedBox(height: 10),
            Text(
              'Buying nothing more; waiting for '
              '${_runner.inFlight == 1 ? 'the contract' : '${_runner.inFlight} contracts'} '
              'already bought to end.',
              style: TextStyle(color: GlassLiquidTheme.accentOrange),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 28,
            runSpacing: 10,
            children: [
              _Figure('Contracts', '${s.trades}'),
              _Figure(
                'Won',
                s.trades == 0 ? '—' : '${s.wins} (${_pct(s.winRate!)})',
              ),
              _Figure('Net', _signed(s.net), colour: _signColour(s.net)),
              _Figure(
                'At one even stake',
                even == null ? '—' : '${_signedPct(even)} a contract',
                colour: even == null ? null : _signColour(even),
              ),
              _Figure('Losses in a row', '${s.streak} (longest ${s.longest})'),
              _Figure('Deepest fall', _money(s.deepest)),
              if (settings.stake.raisesAfterLoss)
                _Figure('Next stake', _money(s.nextStake)),
              if (state != RunState.idle)
                _Figure('In flight', '${_runner.inFlight}'),
            ],
          ),
          if (_runner.events.isNotEmpty) ...[
            const SizedBox(height: 14),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final e in _runner.events.take(60))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 64,
                            child: Text(
                              _clock(e.at, seconds: true),
                              style: TextStyle(
                                fontSize: 12,
                                color: GlassLiquidTheme.textTertiary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              e.text,
                              style: TextStyle(
                                fontSize: 12,
                                color: switch (e.kind) {
                                  RunEventKind.won =>
                                    GlassLiquidTheme.accentGreen,
                                  RunEventKind.lost =>
                                    GlassLiquidTheme.accentRed,
                                  RunEventKind.stopped =>
                                    GlassLiquidTheme.accentOrange,
                                  RunEventKind.info =>
                                    GlassLiquidTheme.textSecondary,
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _evidence(StrategySpec spec) {
    final head = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: GlassLiquidTheme.textTertiary,
    );
    final cell = TextStyle(fontSize: 13, color: GlassLiquidTheme.textPrimary);
    Widget c(String text, double width, {TextStyle? style, Color? colour}) =>
        SizedBox(
          width: width,
          child: Text(text, style: (style ?? cell).copyWith(color: colour)),
        );
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'What testing found',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 10),
          _Banner(
            colour: _standingColour(spec.standing),
            icon: _standingIcon(spec.standing),
            text: spec.verdict,
          ),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    c('Test', 150, style: head),
                    c('When', 190, style: head),
                    c('Length', 80, style: head),
                    c('Contracts', 80, style: head),
                    c('Won', 70, style: head),
                    c('Needed', 70, style: head),
                  ],
                ),
                const SizedBox(height: 6),
                for (final e in spec.evidence) ...[
                  Row(
                    children: [
                      c(e.test, 150),
                      c(e.period, 190),
                      c(e.duration?.label ?? '—', 80),
                      c(e.contracts == null ? '—' : _count(e.contracts!), 80),
                      c(
                        e.winRate == null ? '—' : _pct(e.winRate!),
                        70,
                        colour: _verdictColour(e),
                      ),
                      c(e.needed == null ? '—' : _pct(e.needed!), 70),
                    ],
                  ),
                  if (e.note != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2, bottom: 4),
                      child: SizedBox(
                        width: 640,
                        child: Text(
                          e.note!,
                          style: TextStyle(
                            fontSize: 12,
                            fontStyle: FontStyle.italic,
                            color: GlassLiquidTheme.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 6),
                ],
              ],
            ),
          ),
          Text(
            'Figures as of ${spec.testedAsOf}. A win rate is green or red only '
            'when it is more than two standard errors from what was needed; '
            'closer than that, it could be luck either way.',
            style: TextStyle(
              fontSize: 11,
              color: GlassLiquidTheme.textTertiary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _record(StrategySpec spec) {
    final practice = _practice;
    final live = _live;
    final n = _limits.minDemoTrades;
    final gate = practice == null ? null : _gate(practice);
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'This desk\'s record with it',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Read again',
                onPressed: _loadRecord,
                icon: const Icon(Icons.refresh, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (practice == null)
            const LinearProgressIndicator()
          else ...[
            _recordLine('Practice', practice),
            if (live != null && live.trades > 0) _recordLine('Live', live),
            const SizedBox(height: 10),
            if (n > 0)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    gate == null
                        ? Icons.check_circle_outline
                        : Icons.hourglass_empty,
                    size: 18,
                    color: gate == null
                        ? GlassLiquidTheme.accentGreen
                        : GlassLiquidTheme.accentOrange,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      gate ??
                          'Its practice record would let it trade a live '
                              'account, once live trading is armed under '
                              'Risk.',
                      style: TextStyle(
                        fontSize: 12,
                        color: GlassLiquidTheme.textSecondary,
                      ),
                    ),
                  ),
                ],
              )
            else
              Text(
                'Live trading does not wait for a practice record: the '
                'practice requirement is switched off under Risk.',
                style: TextStyle(
                  fontSize: 12,
                  color: GlassLiquidTheme.accentOrange,
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// Why the desk would refuse this strategy a live order, or null. The same
  /// reading as the desk's own gate.
  String? _gate(TrackRecord r) {
    final n = _limits.minDemoTrades;
    final last = r.trades > n ? 'its last $n' : 'its';
    if (r.trades < n) {
      return 'Live trading opens for it after $n practice contracts of its own '
          'that made money together, and at one even stake each. '
          '${r.trades} so far.';
    }
    if (r.net <= 0) {
      return 'Not on a live account: $last practice contracts lost money.';
    }
    final even = r.perStakeAverage ?? 0;
    if (_sizeIsStake && even <= 0) {
      return 'Not on a live account: $last practice contracts made money only '
          'through the stake sizes. At one even stake each they '
          '${even == 0 ? 'made nothing' : 'lost ${_pct(-even)} of every stake'}.';
    }
    return null;
  }

  Widget _recordLine(String label, TrackRecord r) {
    final even = r.perStakeAverage;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        spacing: 28,
        runSpacing: 6,
        children: [
          _Figure(label, '${_count(r.trades)} contracts'),
          _Figure('Won', r.winRate == null ? '—' : _pct(r.winRate!)),
          _Figure('Net', _signed(r.net), colour: _signColour(r.net)),
          _Figure(
            'At one even stake',
            even == null ? '—' : '${_signedPct(even)} a contract',
            colour: even == null ? null : _signColour(even),
          ),
        ],
      ),
    );
  }

  Widget _settingsPanel(StrategySpec spec) {
    final settings = _current;
    final locked = _runningThis;
    final raises = spec.cadence == Cadence.backToBack;
    Widget field(
      TextEditingController c,
      String label,
      String helper, {
      double width = 220,
    }) => SizedBox(
      width: width,
      child: TextField(
        controller: c,
        enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 4,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
        onSubmitted: (_) async {
          final problem = await _saveTyped();
          if (problem != null) _say(problem, bad: true);
        },
      ),
    );
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'How it runs here',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
              ),
              if (!locked)
                TextButton(
                  onPressed: _restoreTested,
                  child: const Text('As it was tested'),
                ),
            ],
          ),
          if (locked)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Running: stop it to change these.',
                style: TextStyle(
                  fontSize: 12,
                  color: GlassLiquidTheme.textTertiary,
                ),
              ),
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 14,
            crossAxisAlignment: WrapCrossAlignment.start,
            children: [
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<ContractDuration>(
                  // Keyed, so choosing another strategy shows its length
                  // rather than the field keeping the last one's.
                  key: ValueKey('${spec.id}-${settings.duration.code}'),
                  initialValue: settings.duration,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Contract length',
                    helperText: 'Only the lengths it was tested at.',
                    helperMaxLines: 2,
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (final d in spec.durations)
                      DropdownMenuItem(value: d, child: Text(d.label)),
                  ],
                  onChanged: locked
                      ? null
                      : (d) {
                          if (d != null) {
                            unawaited(_save(settings.copyWith(duration: d)));
                          }
                        },
                ),
              ),
              field(
                _base,
                raises ? 'First stake' : 'Stake',
                raises
                    ? 'And the stake after every win.'
                    : 'The same on every contract.',
              ),
              if (raises) ...[
                field(
                  _add,
                  'After a loss, add',
                  'Times the loss. 1.5 makes the next stake 2.5x the one '
                      'lost; 0 keeps the stake even.',
                ),
                field(
                  _reset,
                  'Reset after one loss of',
                  'One loss this big puts the stake back to the first, '
                      'ending the run of raises.',
                ),
              ],
              field(
                _target,
                'Stop at a session profit of',
                'Empty runs until stopped.',
              ),
            ],
          ),
          if (spec.symbols.length > 1) ...[
            const SizedBox(height: 14),
            Text(
              'Instruments',
              style: TextStyle(
                fontSize: 12,
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final sym in spec.symbols)
                  FilterChip(
                    label: Text(_symbol(sym)),
                    selected: settings.symbols.contains(sym),
                    onSelected: locked
                        ? null
                        : (on) {
                            final next = on
                                ? [
                                    for (final s in spec.symbols)
                                      if (s == sym ||
                                          settings.symbols.contains(s))
                                        s,
                                  ]
                                : [
                                    for (final s in settings.symbols)
                                      if (s != sym) s,
                                  ];
                            if (next.isEmpty) {
                              _say('It needs at least one instrument.');
                              return;
                            }
                            unawaited(_save(settings.copyWith(symbols: next)));
                          },
                  ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 10),
            Text(
              'Trades ${_symbol(spec.symbols.single)} only: the one it was '
              'tested on.',
              style: TextStyle(
                fontSize: 12,
                color: GlassLiquidTheme.textTertiary,
              ),
            ),
          ],
          if (!locked) ...[
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () async {
                  final problem = await _saveTyped();
                  if (problem != null) {
                    _say(problem, bad: true);
                  } else {
                    _say('Saved.');
                  }
                },
                icon: const Icon(Icons.save_outlined, size: 18),
                label: const Text('Save'),
              ),
            ),
          ],
          if (!raises) ...[
            const SizedBox(height: 10),
            _evenStakeCheck(settings),
          ],
        ],
      ),
    );
  }

  /// For an even stake: whether the desk's limits let it through at all.
  Widget _evenStakeCheck(StrategySettings settings) {
    final steps = ladderAgainst(
      StakeRule(base: settings.stake.base),
      _limits,
      balance: _desk?.account?.balance,
      sizeIsStake: _sizeIsStake,
    );
    final why = steps.first.refusedBy;
    return Text(
      why == null
          ? 'A stake of ${_money(settings.stake.base)} is inside your limits. '
                'The pause after ${_limits.lossStreak} losses in a row and the '
                'day\'s loss cap still apply as it runs.'
          : 'A stake of ${_money(settings.stake.base)} would be refused: it is '
                '$why.',
      style: TextStyle(
        fontSize: 12,
        color: why == null
            ? GlassLiquidTheme.textSecondary
            : GlassLiquidTheme.accentRed,
      ),
    );
  }

  Widget _ladder() {
    final settings = _current;
    final account = _desk?.account;
    final steps = ladderAgainst(
      settings.stake,
      _limits,
      balance: account?.balance,
      sizeIsStake: _sizeIsStake,
    );
    final stop = _firstRefused(steps);
    // Rows past the first refusal are never reached: the strategy has
    // stopped by then.
    final stopAt = stop == null ? steps.length : steps.indexOf(stop);
    final head = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: GlassLiquidTheme.textTertiary,
    );
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'The stake ladder against your limits',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'What a run of losses asks for, step by step, and which of the '
            'desk\'s limits refuses it. Checked against the limits set under '
            'Risk${account == null ? '' : ' and a balance of ${_money(account.balance)}'}'
            ', with nothing else lost today.',
            style: TextStyle(
              fontSize: 12,
              color: GlassLiquidTheme.textTertiary,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox(width: 92, child: Text('Losses so far', style: head)),
              SizedBox(width: 84, child: Text('Next stake', style: head)),
              SizedBox(
                width: 112,
                child: Text('Lost if it loses', style: head),
              ),
              Expanded(child: Text('Your limits', style: head)),
            ],
          ),
          const SizedBox(height: 4),
          for (final (i, s) in steps.indexed)
            Builder(
              builder: (_) {
                final refused = i == stopAt;
                final grey = i > stopAt;
                final colour = grey
                    ? GlassLiquidTheme.textTertiary
                    : refused
                    ? GlassLiquidTheme.accentRed
                    : GlassLiquidTheme.textPrimary;
                final style = TextStyle(
                  fontSize: 13,
                  color: colour,
                  fontFeatures: const [FontFeature.tabularFigures()],
                );
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 92,
                        child: Text('${s.step.losses - 1}', style: style),
                      ),
                      SizedBox(
                        width: 84,
                        child: Text(_money(s.step.stake), style: style),
                      ),
                      SizedBox(
                        width: 112,
                        child: Text(_money(s.step.lostSoFar), style: style),
                      ),
                      Expanded(
                        child: Text(
                          grey
                              ? 'not reached'
                              : refused
                              ? 'Refused: ${s.refusedBy}'
                              : 'allowed',
                          style: style.copyWith(
                            fontWeight: refused ? FontWeight.bold : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          const SizedBox(height: 10),
          Text(
            stop == null
                ? 'Your limits allow every step. A run of ${steps.length} '
                      'losses costs ${_money(steps.last.step.lostSoFar)} before '
                      'the stake goes back to ${_money(settings.stake.base)}.'
                : stop.step.losses == 1
                ? 'With these limits it cannot start: the first stake is '
                      'refused.'
                : 'With these limits it stops after ${stop.step.losses - 1} '
                      'losses in a row. As tested it would carry on to '
                      '${steps.length} (${_money(steps.last.step.lostSoFar)} '
                      'lost) -- changing that is a manager\'s decision, under '
                      'Risk.',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: stop == null
                  ? GlassLiquidTheme.accentRed
                  : GlassLiquidTheme.accentOrange,
            ),
          ),
        ],
      ),
    );
  }

  /// Where a person's limits stop a run of losses, in a sentence.
  static String _stopText(
    List<LimitedStep> ladder,
    LimitedStep? stop,
    String currency,
  ) {
    if (stop == null) {
      return 'Your limits allow every step of it: ${ladder.length} losses in '
          'a row cost $currency ${_money(ladder.last.step.lostSoFar)}.';
    }
    final k = stop.step.losses;
    if (k == 1) {
      return 'Your limits refuse even its first stake: '
          '${_money(stop.step.stake)} is ${stop.refusedBy}.';
    }
    return 'Your limits stop it after ${k - 1} losses in a row, with '
        '$currency ${_money(ladder[k - 2].step.lostSoFar)} lost: the next '
        'stake, ${_money(stop.step.stake)}, is refused -- ${stop.refusedBy}. '
        'It stops there and does not try again.';
  }

  static LimitedStep? _firstRefused(List<LimitedStep> steps) {
    for (final s in steps) {
      if (s.refusedBy != null) return s;
    }
    return null;
  }

  /// Green or red only beyond two standard errors of what was needed, as
  /// the forward test reads it.
  static Color? _verdictColour(Evidence e) {
    final w = e.winRate, need = e.needed, n = e.contracts;
    if (w == null || need == null || n == null || n == 0) return null;
    final z = (w - need) / math.sqrt(need * (1 - need) / n);
    if (z > 2) return GlassLiquidTheme.accentGreen;
    if (z < -2) return GlassLiquidTheme.accentRed;
    return null;
  }
}

class _StrategyTile extends StatelessWidget {
  const _StrategyTile({
    super.key,
    required this.spec,
    required this.selected,
    required this.running,
    required this.onTap,
  });

  final StrategySpec spec;
  final bool selected;
  final bool running;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: selected
            ? GlassLiquidTheme.accentBlue.withValues(alpha: 0.14)
            : GlassLiquidTheme.surfaceChip,
        border: Border.all(
          color: selected
              ? GlassLiquidTheme.accentBlue.withValues(alpha: 0.6)
              : GlassLiquidTheme.textTertiary.withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  spec.name,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: GlassLiquidTheme.textPrimary,
                  ),
                ),
              ),
              if (running) ...[
                GlassChip(
                  label: 'Running',
                  color: GlassLiquidTheme.accentGreen,
                ),
                const SizedBox(width: 6),
              ],
              GlassChip(
                label: spec.standing.label,
                color: _standingColour(spec.standing),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            spec.summary,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: GlassLiquidTheme.textSecondary,
            ),
          ),
        ],
      ),
    ),
  );
}

class _Banner extends StatelessWidget {
  const _Banner({required this.colour, required this.icon, required this.text});

  final Color colour;
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(10),
      color: colour.withValues(alpha: 0.12),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: colour),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 13, color: GlassLiquidTheme.textPrimary),
          ),
        ),
      ],
    ),
  );
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.value, {this.colour});

  final String label;
  final String value;
  final Color? colour;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        label,
        style: TextStyle(fontSize: 11, color: GlassLiquidTheme.textTertiary),
      ),
      const SizedBox(height: 2),
      Text(
        value,
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: colour ?? GlassLiquidTheme.textPrimary,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

Color _standingColour(Standing s) => switch (s) {
  Standing.ahead => GlassLiquidTheme.accentGreen,
  Standing.notDecided => GlassLiquidTheme.accentOrange,
  Standing.behind => GlassLiquidTheme.accentRed,
};

IconData _standingIcon(Standing s) => switch (s) {
  Standing.ahead => Icons.trending_up,
  Standing.notDecided => Icons.help_outline,
  Standing.behind => Icons.trending_down,
};

Color? _signColour(double v) => v > 0
    ? GlassLiquidTheme.accentGreen
    : v < 0
    ? GlassLiquidTheme.accentRed
    : null;

/// Synthetic indices have no six-letter shape for [symbolLabel] to read.
String _symbol(String s) =>
    symbolLabel(s, brokerName: s == '1HZ25V' ? 'Volatility 25 (1s)' : null);

String _money(double v) => v.toStringAsFixed(2);
String _signed(double v) => v > 0 ? '+${_money(v)}' : _money(v);
String _pct(double v) => '${(v * 100).toStringAsFixed(1)}%';
String _signedPct(double v) => v > 0 ? '+${_pct(v)}' : _pct(v);
String _plain(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

String _count(int n) {
  final s = '$n';
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}

String _clock(DateTime t, {bool seconds = false}) {
  final l = t.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(l.hour)}:${two(l.minute)}${seconds ? ':${two(l.second)}' : ''}';
}

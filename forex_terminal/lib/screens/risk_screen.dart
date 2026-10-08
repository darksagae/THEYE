import 'package:flutter/material.dart';
import 'package:theye_pos/theye_pos.dart';
import 'package:theye_ui/theye_ui.dart';

import '../db/forex_terminal_database.dart';
import '../trading/desk.dart';

/// The limits, and the switch that arms live trading.
///
/// Manager-only, and that is the whole point: a limit a trader can raise is
/// not a limit. Everything here is enforced in `TradingDesk.place`, not in
/// the order ticket, so a screen cannot get past it by not asking.
class RiskScreen extends StatefulWidget {
  const RiskScreen({super.key});

  @override
  State<RiskScreen> createState() => _RiskScreenState();
}

class _RiskScreenState extends State<RiskScreen> {
  final _size = TextEditingController();
  final _open = TextEditingController();
  final _cap = TextEditingController();
  final _stakePct = TextEditingController();
  final _dayPct = TextEditingController();
  final _streak = TextEditingController();
  final _pause = TextEditingController();
  final _practice = TextEditingController();

  RiskLimits _limits = const RiskLimits();
  TrackRecord? _record;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _size.dispose();
    _open.dispose();
    _cap.dispose();
    _stakePct.dispose();
    _dayPct.dispose();
    _streak.dispose();
    _pause.dispose();
    _practice.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final db = ForexDatabase.instance;
    final l = await db.limits();
    final record = await db.trackRecord(
      demo: true,
      last: l.minDemoTrades > 0 ? l.minDemoTrades : null,
    );
    if (!mounted) return;
    setState(() {
      _limits = l;
      _record = record;
      _size.text = '${l.maxPositionSize}';
      _open.text = '${l.maxOpenPositions}';
      _cap.text = '${l.dailyLossCap}';
      _stakePct.text = '${l.maxStakePct}';
      _dayPct.text = '${l.dailyLossPct}';
      _streak.text = '${l.lossStreak}';
      _pause.text = '${l.cooldownMinutes}';
      _practice.text = '${l.minDemoTrades}';
      _loading = false;
    });
  }

  Future<void> _save(RiskLimits next) async {
    await ForexDatabase.instance.saveLimits(
      next,
      operator: Session.instance.username.isEmpty
          ? 'unknown'
          : Session.instance.username,
    );
    await _load();
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Limits saved.')));
    }
  }

  Future<void> _saveTyped() async {
    final size = double.tryParse(_size.text.trim());
    final open = int.tryParse(_open.text.trim());
    final cap = double.tryParse(_cap.text.trim());
    final stakePct = double.tryParse(_stakePct.text.trim());
    final dayPct = double.tryParse(_dayPct.text.trim());
    final streak = int.tryParse(_streak.text.trim());
    final pause = int.tryParse(_pause.text.trim());
    final practice = int.tryParse(_practice.text.trim());
    if (size == null ||
        open == null ||
        cap == null ||
        stakePct == null ||
        dayPct == null ||
        streak == null ||
        pause == null ||
        practice == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Every limit must be a number.')),
      );
      return;
    }
    await _save(
      _limits.copyWith(
        maxPositionSize: size,
        maxOpenPositions: open,
        dailyLossCap: cap,
        maxStakePct: stakePct,
        dailyLossPct: dayPct,
        lossStreak: streak,
        cooldownMinutes: pause,
        minDemoTrades: practice,
      ),
    );
  }

  /// Why live trading may not be armed yet, or null if it may.
  String? get _notYet {
    final n = _limits.minDemoTrades;
    final r = _record;
    if (n <= 0 || r == null) return null;
    if (r.trades < n) {
      return 'Live trading opens after $n practice trades that are '
          'profitable overall. ${r.trades} are on record so far.';
    }
    if (r.net <= 0) {
      return 'The last ${r.trades} practice trades netted '
          '${r.net.toStringAsFixed(2)}. A method that loses on practice '
          'money loses faster on real money.';
    }
    // The desk's own second test: where a size is a stake, the same trades
    // at one even stake each must have made money too, or the profit came
    // from raising stakes after losses rather than from the calls.
    final even = r.perStakeAverage ?? 0;
    if (_sizeIsStake && even <= 0) {
      return 'The last ${r.trades} practice trades made money only because of '
          'how the stakes were sized. At one even stake each they would have '
          '${even == 0 ? 'made nothing' : 'lost ${(-even * 100).toStringAsFixed(1)}% of every stake'}'
          ' -- the calls themselves did not beat the payout.';
    }
    return null;
  }

  bool get _sizeIsStake =>
      TradingDesk.isConfigured && TradingDesk.instance.broker.sizeIsStake;

  /// Arming live trading takes more than a toggle. The account id has to be
  /// typed back, because the mistake this is guarding against is somebody
  /// flipping a switch while thinking about something else.
  Future<void> _arm() async {
    final account = TradingDesk.isConfigured
        ? TradingDesk.instance.account
        : null;
    if (account == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Attach an account first.')));
      return;
    }
    final notYet = _notYet;
    if (notYet != null) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Not yet'),
          content: Text(notYet),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Back to practice'),
            ),
          ],
        ),
      );
      return;
    }
    final typed = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Arm live trading'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Orders will spend real money on ${account.accountId}. '
              'Type the account id to confirm.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: typed,
              autofocus: true,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(c, typed.text.trim() == account.accountId),
            style: FilledButton.styleFrom(
              backgroundColor: GlassLiquidTheme.accentRed,
            ),
            child: const Text('Arm'),
          ),
        ],
      ),
    );
    typed.dispose();
    if (ok ?? false) await _save(_limits.copyWith(liveArmed: true));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return GlassScreen(
      header: GlassHeader(
        icon: Icons.shield_rounded,
        title: 'Risk',
        pill: _limits.liveArmed ? 'LIVE ARMED' : 'Live disarmed',
      ),
      child: SingleChildScrollView(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: GlassPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Limits',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: GlassLiquidTheme.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Checked before every order, by the desk rather than by '
                      'the ticket. An order that breaks one of these is '
                      'refused, and the refusal is written to the audit trail '
                      'with its reason.',
                      style: TextStyle(
                        fontSize: 12,
                        color: GlassLiquidTheme.textTertiary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _field(
                      _size,
                      'Largest position',
                      'Any single order above '
                          'this is refused.',
                    ),
                    const SizedBox(height: 12),
                    _field(
                      _open,
                      'Most positions at once',
                      'A new order is '
                          'refused once this many are open.',
                    ),
                    const SizedBox(height: 12),
                    _field(
                      _cap,
                      'Day\'s loss cap',
                      'Trading stops for the day '
                          'once realised losses reach this. Live and practice '
                          'are counted apart.',
                    ),
                    const SizedBox(height: 12),
                    _field(
                      _dayPct,
                      'Day\'s loss cap, % of balance',
                      'The same cap written as a share of the balance the day '
                          'opened on. The lower of the two applies. 0 turns it '
                          'off.',
                    ),
                    const SizedBox(height: 12),
                    _field(
                      _stakePct,
                      'Largest stake, % of balance',
                      'Where the order size is a stake, no single order may '
                          'risk more than this share of the balance. 0 turns '
                          'it off.',
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _field(
                            _streak,
                            'Losses in a row',
                            'After this many, trading pauses. 0 turns it off.',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _field(
                            _pause,
                            'Pause, minutes',
                            'How long the pause lasts.',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _field(
                      _practice,
                      'Practice trades before live',
                      'A live order is refused until this many practice trades '
                          'are on record and, together, made money -- at the '
                          'stakes taken and at one even stake each. A '
                          'strategy\'s orders are judged on its own trades. '
                          '0 turns it off.',
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      onPressed: _saveTyped,
                      icon: const Icon(Icons.save, size: 18),
                      label: const Text('Save limits'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: GlassLiquidTheme.spacingMedium),
            SizedBox(
              width: 360,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _live(),
                  const SizedBox(height: GlassLiquidTheme.spacingMedium),
                  _practiceRecord(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The practice account's results, set against what they would need to be.
  /// A win rate means nothing on its own: 55% loses money if the losers are
  /// bigger than the winners, and 40% makes it if they are smaller.
  Widget _practiceRecord() {
    final r =
        _record ??
        const TrackRecord(
          trades: 0,
          wins: 0,
          losses: 0,
          grossWin: 0,
          grossLoss: 0,
        );
    String pct(double? v) =>
        v == null ? '—' : '${(v * 100).toStringAsFixed(1)}%';
    String money(double? v) => v == null ? '—' : v.toStringAsFixed(2);
    final ok = _notYet == null;
    Widget line(String label, String value, {Color? colour}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: GlassLiquidTheme.textSecondary),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: colour ?? GlassLiquidTheme.textPrimary,
            ),
          ),
        ],
      ),
    );
    final n = _limits.minDemoTrades;
    return GlassPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Practice record',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: GlassLiquidTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            n > 0
                ? 'The last $n practice trades. Live trading opens when '
                      'there are $n of them and they made money together, '
                      'and at one even stake each. A strategy is judged on '
                      'its own practice trades: see Strategies.'
                : 'Every practice trade on record.',
            style: TextStyle(
              fontSize: 12,
              color: GlassLiquidTheme.textTertiary,
            ),
          ),
          const SizedBox(height: 12),
          line('Trades', n > 0 ? '${r.trades} of $n' : '${r.trades}'),
          line('Win rate', pct(r.winRate)),
          line('Needed to break even', pct(r.breakEvenWinRate)),
          line('Average win', money(r.averageWin)),
          line('Average loss', money(r.averageLoss)),
          line(
            'Per trade',
            money(r.expectancy),
            colour: (r.expectancy ?? 0) < 0 ? GlassLiquidTheme.accentRed : null,
          ),
          line(
            'Net',
            money(r.net),
            colour: r.net < 0
                ? GlassLiquidTheme.accentRed
                : r.net > 0
                ? GlassLiquidTheme.accentGreen
                : null,
          ),
          if (_sizeIsStake)
            // Net with the stake sizes taken out. A run of raised stakes can
            // make the net positive on calls that lost to the payout; this
            // line cannot be moved that way.
            line(
              'At one even stake',
              r.perStakeAverage == null
                  ? '—'
                  : '${r.perStakeAverage! > 0 ? '+' : ''}'
                        '${(r.perStakeAverage! * 100).toStringAsFixed(1)}% '
                        'a trade',
              colour: (r.perStakeAverage ?? 0) < 0
                  ? GlassLiquidTheme.accentRed
                  : (r.perStakeAverage ?? 0) > 0
                  ? GlassLiquidTheme.accentGreen
                  : null,
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                ok ? Icons.check_circle_outline : Icons.hourglass_empty,
                size: 18,
                color: ok
                    ? GlassLiquidTheme.accentGreen
                    : GlassLiquidTheme.accentOrange,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  ok ? 'Live trading may be armed.' : 'Keep practising.',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: ok
                        ? GlassLiquidTheme.accentGreen
                        : GlassLiquidTheme.accentOrange,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _live() => GlassPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Live trading',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: GlassLiquidTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'A practice account trades whether or not this is armed. A live '
          'account will not send a single order until it is.',
          style: TextStyle(fontSize: 12, color: GlassLiquidTheme.textTertiary),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color:
                (_limits.liveArmed
                        ? GlassLiquidTheme.accentRed
                        : GlassLiquidTheme.accentGreen)
                    .withValues(alpha: 0.13),
          ),
          child: Row(
            children: [
              Icon(
                _limits.liveArmed
                    ? Icons.warning_amber_rounded
                    : Icons.lock_outline,
                color: _limits.liveArmed
                    ? GlassLiquidTheme.accentRed
                    : GlassLiquidTheme.accentGreen,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _limits.liveArmed
                      ? 'Armed. Live orders will be sent.'
                      : 'Disarmed. Live orders are refused.',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: _limits.liveArmed
                        ? GlassLiquidTheme.accentRed
                        : GlassLiquidTheme.accentGreen,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_limits.liveArmed)
          // Disarming is one click and needs no confirmation. Every guard
          // here is against arming by accident; making it hard to stop would
          // be guarding the wrong direction.
          OutlinedButton.icon(
            onPressed: () => _save(_limits.copyWith(liveArmed: false)),
            icon: const Icon(Icons.lock_outline, size: 18),
            label: const Text('Disarm'),
          )
        else
          FilledButton.icon(
            onPressed: _arm,
            icon: const Icon(Icons.lock_open, size: 18),
            label: const Text('Arm live trading'),
            style: FilledButton.styleFrom(
              backgroundColor: GlassLiquidTheme.accentRed,
            ),
          ),
      ],
    ),
  );

  Widget _field(TextEditingController c, String label, String helper) =>
      TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 3,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      );
}

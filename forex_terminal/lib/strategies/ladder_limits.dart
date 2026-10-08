import '../db/forex_terminal_database.dart';
import 'stake_rule.dart';

/// One rung of a stake ladder, and the limit that would refuse it.
class LimitedStep {
  const LimitedStep(this.step, this.refusedBy);

  final LadderStep step;

  /// Why the desk would refuse this stake, or null if it would send it.
  final String? refusedBy;
}

/// The stakes [rule] climbs through a run of losses, each checked against
/// [limits] the way `TradingDesk.place` checks an order, in the same order.
///
/// Worked out ahead of time for a person deciding whether to start. For a
/// strategy that raises its stake after every loss, the desk's own limits are
/// what stop it, and where they stop it is the most important thing to know
/// before it runs. [balance] is the account's, and the check assumes nothing
/// else has been lost today. Without a balance, the limits written as a share
/// of it are left out.
List<LimitedStep> ladderAgainst(
  StakeRule rule,
  RiskLimits limits, {
  double? balance,
  bool sizeIsStake = true,
}) {
  final out = <LimitedStep>[];
  var lostBefore = 0.0;
  for (final step in rule.ladder()) {
    out.add(
      LimitedStep(
        step,
        _refusal(step, lostBefore, limits, balance, sizeIsStake),
      ),
    );
    lostBefore = step.lostSoFar;
  }
  return out;
}

String? _refusal(
  LadderStep step,
  double lostBefore,
  RiskLimits l,
  double? balance,
  bool sizeIsStake,
) {
  final stake = step.stake;
  if (stake > l.maxPositionSize) {
    return 'over the largest position, ${_n(l.maxPositionSize)}';
  }
  if (sizeIsStake && balance != null && l.maxStakePct > 0) {
    // The balance as it will be by then: every stake before this one lost.
    final most = (balance - lostBefore) * l.maxStakePct / 100;
    if (stake > most) {
      return 'over ${_n(l.maxStakePct)}% of the balance, '
          '${most.toStringAsFixed(2)}';
    }
  }
  var cap = l.dailyLossCap;
  if (balance != null && l.dailyLossPct > 0) {
    final share = balance * l.dailyLossPct / 100;
    if (share < cap) cap = share;
  }
  if (lostBefore >= cap) {
    return 'the day\'s loss cap of ${cap.toStringAsFixed(2)}';
  }
  if (l.lossStreak > 0 &&
      l.cooldownMinutes > 0 &&
      step.losses - 1 >= l.lossStreak) {
    return 'the pause after ${l.lossStreak} losses in a row';
  }
  return null;
}

String _n(double v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

/// How a strategy sizes its next stake.
///
/// One small rule covers both shapes the tested strategies use: an even
/// stake every time, and the recovery rule the uploaded Deriv Bot file uses
/// -- after a loss, the next stake is the last one plus a multiple of what
/// was lost; after a win, back to the first stake.
class StakeRule {
  const StakeRule({
    required this.base,
    this.addOnLoss = 0,
    this.resetAtLoss,
    this.target,
  });

  /// The first stake, and the stake after every win.
  final double base;

  /// After a loss the next stake is the last one plus this many times the
  /// loss. 1.5 in the uploaded bot (so 2.5x the stake just lost); 0 for an
  /// even stake every time.
  final double addOnLoss;

  /// A single loss at least this big puts the stake back to [base]. The
  /// bot's "Limite de Perda". It ends a run of raises; it does not stop the
  /// session.
  final double? resetAtLoss;

  /// Stop once the session has made this much. The bot's "Expectativa de
  /// Lucro". Null or zero: run until stopped.
  final double? target;

  bool get raisesAfterLoss => addOnLoss > 0;

  /// The stake after a contract that netted [net] on [stake].
  double next(double stake, double net) {
    if (net > 0 || !raisesAfterLoss) return base;
    if (resetAtLoss != null && -net >= resetAtLoss!) return base;
    return cents(stake + addOnLoss * -net);
  }

  /// The stakes a run of losses walks up, one row per loss, until the rule
  /// puts the stake back to [base] -- or [max] rows, for a rule with no reset.
  List<LadderStep> ladder({int max = 15}) {
    final out = <LadderStep>[];
    var stake = base, lost = 0.0;
    for (var k = 1; k <= max; k++) {
      lost = cents(lost + stake);
      out.add(LadderStep(losses: k, stake: stake, lostSoFar: lost));
      final after = next(stake, -stake);
      if (!raisesAfterLoss || after == base) break;
      stake = after;
    }
    return out;
  }

  bool get hasTarget => target != null && target! > 0;

  Map<String, Object?> toJson() => {
    'base': base,
    'addOnLoss': addOnLoss,
    'resetAtLoss': resetAtLoss,
    'target': target,
  };

  static StakeRule fromJson(Map<String, Object?> j, StakeRule fallback) =>
      StakeRule(
        base: (j['base'] as num?)?.toDouble() ?? fallback.base,
        addOnLoss: (j['addOnLoss'] as num?)?.toDouble() ?? fallback.addOnLoss,
        resetAtLoss: j.containsKey('resetAtLoss')
            ? (j['resetAtLoss'] as num?)?.toDouble()
            : fallback.resetAtLoss,
        target: j.containsKey('target')
            ? (j['target'] as num?)?.toDouble()
            : fallback.target,
      );
}

/// One rung: the stake placed after [losses] - 1 losses in a row, and what
/// the run has cost once that one is lost too.
class LadderStep {
  const LadderStep({
    required this.losses,
    required this.stake,
    required this.lostSoFar,
  });

  final int losses;
  final double stake;
  final double lostSoFar;
}

/// Half up, to the cent, as Deriv charges. The nudge stops 0.875 -- stored
/// as 0.87499... -- rounding down to 0.87 when Deriv would charge 0.88.
double cents(double v) => (v * 100 + 0.5 + 1e-7).floorToDouble() / 100;

import 'dart:convert';

import '../brokers/broker.dart';
import 'stake_rule.dart';

/// When a strategy buys.
enum Cadence {
  /// The next contract the moment the last one has ended, as a Deriv Bot
  /// loop does.
  backToBack,

  /// When a one-minute bar closes and the rule says so. At most one contract
  /// per instrument at a time, as in the forward test.
  onBarClose,
}

/// Where testing has left a strategy, in the forward test's own three words.
/// "Ahead" and "behind" mean beyond luck (more than two standard errors from
/// break-even); anything closer is not decided, however it looks.
enum Standing {
  ahead('Ahead'),
  notDecided('Not decided'),
  behind('Behind');

  const Standing(this.label);
  final String label;
}

/// One line of what testing found.
class Evidence {
  const Evidence({
    required this.test,
    required this.period,
    this.duration,
    this.contracts,
    this.winRate,
    this.needed,
    this.note,
  });

  /// What kind of test: 'History', 'Hold-out', 'Live paper test'.
  final String test;

  /// When, in words: 'Jul–Aug 2026'.
  final String period;
  final ContractDuration? duration;
  final int? contracts;

  /// The share that won, 0..1.
  final double? winRate;

  /// The share that had to win to break even at the payout assumed.
  final double? needed;

  /// Anything a win rate does not say.
  final String? note;
}

/// One rule the desk can run, with what is known about it.
///
/// Everything a person needs to decide whether to run it is here, not only
/// the rule: what it does, how it was tested, and what the testing found --
/// including when that is "it loses".
class StrategySpec {
  const StrategySpec({
    required this.id,
    required this.name,
    required this.summary,
    required this.rules,
    required this.cadence,
    required this.symbols,
    required this.durations,
    required this.stake,
    required this.standing,
    required this.verdict,
    required this.evidence,
    required this.testedAsOf,
    this.alwaysSide,
    this.signal,
    this.source,
  }) : assert(
         (cadence == Cadence.backToBack) == (alwaysSide != null),
         'a back-to-back strategy buys one side every time',
       ),
       assert(
         (cadence == Cadence.onBarClose) == (signal != null),
         'a bar-close strategy needs a signal',
       );

  /// Stable, and written on every order and trade the strategy places, so
  /// never renamed once shipped.
  final String id;
  final String name;
  final String summary;
  final List<String> rules;
  final Cadence cadence;

  /// The instruments it was tested on, and the only ones it trades.
  final List<String> symbols;

  /// The contract lengths it was tested at. The first is the default.
  final List<ContractDuration> durations;

  /// The side a back-to-back strategy buys every time.
  final Side? alwaysSide;

  /// For a bar-close strategy: +1 Rise, -1 Fall, 0 nothing, given the closes
  /// up to and including the bar that just closed, and when it opened.
  final int Function(List<double> closes, DateTime barStart)? signal;

  /// The stake rule it was tested with.
  final StakeRule stake;

  final Standing standing;

  /// One or two sentences: what the tests say, without softening.
  final String verdict;
  final List<Evidence> evidence;

  /// The date the figures above were taken. The desk's own practice record
  /// with the strategy is read live, beside them.
  final String testedAsOf;

  /// Where the rule came from, when it was not designed here.
  final String? source;
}

/// What a person chose for one strategy: how long its contracts run, how it
/// stakes, and which of its instruments it trades.
class StrategySettings {
  const StrategySettings({
    required this.duration,
    required this.stake,
    required this.symbols,
  });

  factory StrategySettings.defaults(StrategySpec spec) => StrategySettings(
    duration: spec.durations.first,
    stake: spec.stake,
    symbols: spec.symbols,
  );

  final ContractDuration duration;
  final StakeRule stake;
  final List<String> symbols;

  StrategySettings copyWith({
    ContractDuration? duration,
    StakeRule? stake,
    List<String>? symbols,
  }) => StrategySettings(
    duration: duration ?? this.duration,
    stake: stake ?? this.stake,
    symbols: symbols ?? this.symbols,
  );

  String encode() => jsonEncode({
    'duration': duration.code,
    'stake': stake.toJson(),
    'symbols': symbols,
  });

  /// Read back what [encode] wrote, keeping only what the strategy still
  /// allows: a duration it was not tested at, or an instrument it does not
  /// trade, falls back to the strategy's own.
  static StrategySettings decode(String? raw, StrategySpec spec) {
    final defaults = StrategySettings.defaults(spec);
    if (raw == null || raw.isEmpty) return defaults;
    try {
      final j = jsonDecode(raw) as Map<String, Object?>;
      final d = ContractDuration.parse(j['duration'] as String?);
      final symbols = (j['symbols'] as List?)
          ?.whereType<String>()
          .where(spec.symbols.contains)
          .toList();
      return StrategySettings(
        duration: d != null && spec.durations.contains(d)
            ? d
            : defaults.duration,
        stake: StakeRule.fromJson(
          (j['stake'] as Map?)?.cast<String, Object?>() ?? const {},
          spec.stake,
        ),
        symbols: symbols == null || symbols.isEmpty ? spec.symbols : symbols,
      );
    } on FormatException {
      return defaults;
    } on TypeError {
      return defaults;
    }
  }
}

/// Every strategy this desk can run, and what testing found for each.
///
/// Only strategies that were actually tested are here, each with its
/// figures and the date they were taken (`tool/research/README.md`,
/// `tool/backtest/README.md` and the forward test's `report.txt` are the
/// sources). The ones that lost are here too, saying so: a list that showed
/// only the promising ones would make every entry look promising.
library;

import '../brokers/broker.dart';
import 'indicators.dart';
import 'stake_rule.dart';
import 'strategy.dart';

const _fx = ['frxEURUSD', 'frxGBPUSD', 'frxUSDJPY', 'frxAUDUSD', 'frxXAUUSD'];
const _m5 = ContractDuration.minutes(5);
const _m15 = ContractDuration.minutes(15);
const _m30 = ContractDuration.minutes(30);
const _t5 = ContractDuration.ticks(5);

/// Forex Rise/Fall on Deriv has paid about 1.90x, so 52.6% must win.
const _fxNeeded = 0.526;

const _evenStake = StakeRule(base: 1);

int _rsi14_20_80(List<double> c, DateTime _) => reversal(rsi(c, 14), 20, 80);
int _rsi14_30_70(List<double> c, DateTime _) => reversal(rsi(c, 14), 30, 70);
int _rsi7_15_85(List<double> c, DateTime _) => reversal(rsi(c, 7), 15, 85);
int _bb20_3(List<double> c, DateTime _) => outsideBands(c, 20, 3.0);

int _rsi7Bb25(List<double> c, DateTime _) {
  final a = reversal(rsi(c, 7), 20, 80);
  if (a == 0) return 0;
  return outsideBands(c, 20, 2.5) == a ? a : 0;
}

int _bb20_3Rollover(List<double> c, DateTime barStart) =>
    newYorkHour(barStart) == 17 ? outsideBands(c, 20, 3.0) : 0;

final List<StrategySpec> strategyCatalog = [
  StrategySpec(
    id: 'wil-bot',
    name: 'Wil Bot',
    source: 'Deriv Bot file wil-bot.xml, uploaded 8 Oct 2026',
    summary:
        'Rise on Volatility 25 (1s), 5 ticks, back to back. After a loss the '
        'next stake adds 1.5x the loss; after a win it goes back to 0.35. '
        'Stops at +1,000.',
    rules: const [
      'Volatility 25 (1s) Index, Rise/Fall, 5 ticks.',
      'Buys Rise every time: there is no signal. The next contract is '
          'bought as soon as the last one ends, about one every 7 seconds.',
      'First stake 0.35, and 0.35 again after every win.',
      'After a loss: the stake plus 1.5x what was lost, which is 2.5x the '
          'stake just lost.',
      'One loss of 1,000 or more puts the stake back to 0.35 (the tenth '
          'loss in a row, at a stake of 1,343).',
      'Stops when the session has made 1,000.',
    ],
    cadence: Cadence.backToBack,
    alwaysSide: Side.buy,
    symbols: const ['1HZ25V'],
    durations: const [_t5],
    stake: const StakeRule(
      base: 0.35,
      addOnLoss: 1.5,
      resetAtLoss: 1000,
      target: 1000,
    ),
    standing: Standing.behind,
    verdict:
        'No edge. On 30 days of Deriv\'s own ticks, Rise won 50.05% of '
        '370,288 five-tick contracts -- a coin -- and 51.3% is needed at a '
        '1.95x payout. The stake rule makes most sessions finish +1,000, '
        'and pays for it with a 2,238 loss whenever ten losses come in a row: '
        '182 times in those 30 days, about every 4 hours. From a 10,000 '
        'balance, about 1 session in 6 loses all of it; the average session '
        'loses about 775.',
    testedAsOf: '8 Oct 2026',
    evidence: const [
      Evidence(
        test: 'History',
        period: '8 Sep – 8 Oct 2026, every tick',
        duration: _t5,
        contracts: 370288,
        winRate: 0.50046,
        needed: 0.5128,
        note: 'Rise every time, back to back. Needed is at 1.95x.',
      ),
      Evidence(
        test: 'The bot left running',
        period: '8 Sep – 8 Oct 2026',
        duration: _t5,
        note:
            '-56,199 over the 30 days: 182 runs of ten losses at -2,238 '
            'each, which the winning runs between them did not cover.',
      ),
      Evidence(
        test: 'Sessions from 10,000',
        period: '20,000 simulated',
        note:
            '83% reach +1,000 (median 2.4 hours); 17% lose the whole '
            'balance; average result -775 a session.',
      ),
      Evidence(
        test: 'Sessions from 1,000',
        period: '20,000 simulated',
        note:
            '40% reach +1,000; 60% lose the whole balance; average '
            'result -191 a session.',
      ),
    ],
  ),
  StrategySpec(
    id: 'rsi14-20-80',
    name: 'RSI14 20/80 reversal',
    summary:
        'When a one-minute bar closes: RSI(14) under 20 buys Rise, over 80 '
        'buys Fall. Forex majors and gold.',
    rules: const [
      'Reads each one-minute bar as it closes on EUR/USD, GBP/USD, USD/JPY, '
          'AUD/USD and gold.',
      'RSI(14) below 20 buys Rise; above 80 buys Fall.',
      'One contract per instrument at a time, 15 or 5 minutes.',
      'The same stake every time.',
    ],
    cadence: Cadence.onBarClose,
    signal: _rsi14_20_80,
    symbols: _fx,
    durations: const [_m15, _m5],
    stake: _evenStake,
    standing: Standing.notDecided,
    verdict:
        'The best rule of round 2: 56.1% on July–August history at 15 '
        'minutes, after being chosen on March–June. On the live feed since '
        '1 Oct it is behind that (47.1% at 15 minutes, 54.1% at 5) -- not '
        'decided either way yet.',
    testedAsOf: '8 Oct 2026',
    evidence: const [
      Evidence(
        test: 'History',
        period: 'Jul–Aug 2026',
        duration: _m15,
        contracts: 1000,
        winRate: 0.5610,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'History',
        period: 'Jul–Aug 2026',
        duration: _m5,
        contracts: 1325,
        winRate: 0.5472,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Live paper test',
        period: '1–8 Oct 2026',
        duration: _m15,
        contracts: 119,
        winRate: 0.471,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Live paper test',
        period: '1–8 Oct 2026',
        duration: _m5,
        contracts: 148,
        winRate: 0.541,
        needed: _fxNeeded,
      ),
    ],
  ),
  StrategySpec(
    id: 'bb20-3-ny17',
    name: 'BB20 3.0 at the New York rollover',
    summary:
        'Only from 17:00 to 18:00 New York time: a one-minute close outside '
        'the 20-bar, 3-sigma band is faded.',
    rules: const [
      'Trades only 17:00–18:00 New York time: 21:00–22:00 UTC until 1 Nov, '
          'then 22:00–23:00.',
      'A one-minute close below the lower band buys Rise; above the upper '
          'band buys Fall (20 bars, 3 standard deviations).',
      'EUR/USD, GBP/USD, USD/JPY, AUD/USD (and gold, which is shut then).',
      'One contract per instrument at a time, 30 or 15 minutes.',
    ],
    cadence: Cadence.onBarClose,
    signal: _bb20_3Rollover,
    symbols: _fx,
    durations: const [_m30, _m15],
    stake: _evenStake,
    standing: Standing.notDecided,
    verdict:
        'The strongest rule found: 71.7% at 30 minutes and 65.5% at 15 on '
        'the 1 Sep – 7 Oct hold-out. It was found after the hold-out had '
        'been used, so it is on trial; its first live night won 6 of 6 and 5 '
        'of 6. Whether Deriv sells Rise/Fall in that hour, and at what '
        'payout, is not yet known.',
    testedAsOf: '8 Oct 2026',
    evidence: const [
      Evidence(
        test: 'History',
        period: 'Jan–Jun 2026',
        duration: _m30,
        contracts: 441,
        winRate: 0.753,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'History',
        period: 'Jul–Aug 2026',
        duration: _m30,
        contracts: 161,
        winRate: 0.752,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Hold-out',
        period: '1 Sep – 7 Oct 2026',
        duration: _m30,
        contracts: 99,
        winRate: 0.717,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Hold-out',
        period: '1 Sep – 7 Oct 2026',
        duration: _m15,
        contracts: 113,
        winRate: 0.655,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Live paper test',
        period: '7 Oct 2026, one night',
        duration: _m30,
        contracts: 6,
        winRate: 1.0,
        needed: _fxNeeded,
        note: 'Six contracts is one evening, not evidence yet.',
      ),
    ],
  ),
  StrategySpec(
    id: 'bb20-3',
    name: 'BB20 3.0 reversal',
    summary:
        'Any hour: a one-minute close outside the 20-bar, 3-sigma band is '
        'faded.',
    rules: const [
      'A one-minute close below the lower band buys Rise; above the upper '
          'band buys Fall (20 bars, 3 standard deviations).',
      'Forex majors and gold, one contract per instrument at a time.',
      '15 or 5 minutes, the same stake every time.',
    ],
    cadence: Cadence.onBarClose,
    signal: _bb20_3,
    symbols: _fx,
    durations: const [_m15, _m5],
    stake: _evenStake,
    standing: Standing.notDecided,
    verdict:
        'Near break-even on history (53.9% at 15 minutes) and on the live '
        'feed so far (55.1% at 15 minutes, 48.4% at 5). Not decided.',
    testedAsOf: '8 Oct 2026',
    evidence: const [
      Evidence(
        test: 'History',
        period: 'Jul–Aug 2026',
        duration: _m15,
        contracts: 1906,
        winRate: 0.5393,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'History',
        period: 'Jul–Aug 2026',
        duration: _m5,
        contracts: 1959,
        winRate: 0.5258,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Live paper test',
        period: '1–8 Oct 2026',
        duration: _m15,
        contracts: 214,
        winRate: 0.551,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Live paper test',
        period: '1–8 Oct 2026',
        duration: _m5,
        contracts: 219,
        winRate: 0.484,
        needed: _fxNeeded,
      ),
    ],
  ),
  StrategySpec(
    id: 'rsi7-bb25',
    name: 'RSI7 20/80 with BB20 2.5',
    summary:
        'RSI(7) beyond 20/80 and the close outside the 2.5-sigma band, '
        'both the same way.',
    rules: const [
      'RSI(7) below 20 and a close under the lower 2.5-sigma band buys '
          'Rise; above 80 and over the upper band buys Fall.',
      'Forex majors and gold, one contract per instrument at a time.',
      '15 or 5 minutes, the same stake every time.',
    ],
    cadence: Cadence.onBarClose,
    signal: _rsi7Bb25,
    symbols: _fx,
    durations: const [_m15, _m5],
    stake: _evenStake,
    standing: Standing.behind,
    verdict:
        'Break-even on history; behind beyond luck at 5 minutes on the '
        'live feed (46.9% of 377).',
    testedAsOf: '8 Oct 2026',
    evidence: const [
      Evidence(
        test: 'History',
        period: 'Jul–Aug 2026',
        duration: _m15,
        contracts: 3198,
        winRate: 0.5297,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Live paper test',
        period: '1–8 Oct 2026',
        duration: _m15,
        contracts: 358,
        winRate: 0.522,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Live paper test',
        period: '1–8 Oct 2026',
        duration: _m5,
        contracts: 377,
        winRate: 0.469,
        needed: _fxNeeded,
      ),
    ],
  ),
  StrategySpec(
    id: 'rsi7-15-85',
    name: 'RSI7 15/85 reversal',
    summary: 'RSI(7) under 15 buys Rise, over 85 buys Fall.',
    rules: const [
      'RSI(7) below 15 buys Rise; above 85 buys Fall.',
      'Forex majors and gold, one contract per instrument at a time.',
      '15 or 5 minutes, the same stake every time.',
    ],
    cadence: Cadence.onBarClose,
    signal: _rsi7_15_85,
    symbols: _fx,
    durations: const [_m15, _m5],
    stake: _evenStake,
    standing: Standing.notDecided,
    verdict:
        'Just above break-even on history (53.9%), below it on the live '
        'feed so far (48.6% at 15 minutes, 49.1% at 5). Not decided.',
    testedAsOf: '8 Oct 2026',
    evidence: const [
      Evidence(
        test: 'History',
        period: 'Jul–Aug 2026',
        duration: _m15,
        contracts: 3001,
        winRate: 0.5388,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Live paper test',
        period: '1–8 Oct 2026',
        duration: _m15,
        contracts: 348,
        winRate: 0.486,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Live paper test',
        period: '1–8 Oct 2026',
        duration: _m5,
        contracts: 432,
        winRate: 0.491,
        needed: _fxNeeded,
      ),
    ],
  ),
  StrategySpec(
    id: 'rsi14-30-70',
    name: 'RSI14 30/70 reversal',
    summary: 'RSI(14) under 30 buys Rise, over 70 buys Fall.',
    rules: const [
      'RSI(14) below 30 buys Rise; above 70 buys Fall.',
      'Forex majors and gold, one contract per instrument at a time.',
      '15 or 5 minutes, the same stake every time.',
    ],
    cadence: Cadence.onBarClose,
    signal: _rsi14_30_70,
    symbols: _fx,
    durations: const [_m15, _m5],
    stake: _evenStake,
    standing: Standing.behind,
    verdict:
        'The textbook setting. Break-even on history and behind beyond luck '
        'on the live feed at both lengths (47.8% of 651, 48.4% of 1,036).',
    testedAsOf: '8 Oct 2026',
    evidence: const [
      Evidence(
        test: 'History',
        period: 'Jul–Aug 2026',
        duration: _m15,
        contracts: 5574,
        winRate: 0.5264,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Live paper test',
        period: '1–8 Oct 2026',
        duration: _m15,
        contracts: 651,
        winRate: 0.478,
        needed: _fxNeeded,
      ),
      Evidence(
        test: 'Live paper test',
        period: '1–8 Oct 2026',
        duration: _m5,
        contracts: 1036,
        winRate: 0.484,
        needed: _fxNeeded,
      ),
    ],
  ),
];

StrategySpec? strategyById(String? id) {
  for (final s in strategyCatalog) {
    if (s.id == id) return s;
  }
  return null;
}

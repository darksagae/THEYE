# Round 3: looking for a 60-70% Rise/Fall rule

The question was whether any rule wins 60-70% of Deriv Rise/Fall contracts on
forex, rather than the 52-56% found in rounds 1 and 2. Break-even at a 1.90x
payout is 52.6%.

## Data and protocol

* Deriv's own 1-minute candles (`fetch_deriv.py`), 5 January to 7 October
  2026, for EUR/USD, GBP/USD, USD/JPY, AUD/USD and gold: 1.33 million bars.
  These are the same prices Deriv settles contracts on.
* The contract is modelled as on Deriv: decide at the close of minute *i*,
  enter on the first tick after it (the next minute's open), exit at the close
  of minute *i+H*. An unchanged price loses. One contract per instrument at a
  time. Replaying the tick feed through `forward_test/engine.py` gives the
  same contracts as this candle model (checked on 29 Sep - 1 Oct).
* The periods were fixed before any results were seen. Rules are chosen on
  **discovery** (Jan-Jun), kept only if they still work on **validation**
  (Jul-Aug), and the **hold-out** (1 Sep - 7 Oct) is looked at once.
* Each rule is applied to all five instruments together. No rule is tuned to
  one instrument.

## What was searched

`search.py` tests 116,640 rule-and-horizon combinations. The triggers are:

* RSI 2/3/5/7/14 at several levels
* Bollinger 20/50 at 2-3.5 sigma
* runs of 4-7 same-coloured candles (faded or followed)
* moves larger than 2-4 ATR (faded or followed)
* 60-bar breakouts (faded or followed)

Each trigger is crossed with session, ADX regime, volatility,
higher-timeframe RSI and spike filters, and with horizons of 1-60 minutes.
`ml.py` adds gradient-boosted trees on 17 features, with the trading
threshold chosen on validation.

## What was found

| | discovery | validation | hold-out |
|---|---|---|---|
| Rules at >= 60% in discovery (>= 150 trades) | 850 | mean 54.3% | |
| Best simple rule, BB20 3.5-sigma fade, 07-24 UTC, 30 min | 61.2% | 65.0% | 59.6% |
| ML model, 30 min, p >= 0.70 | (in-sample) | 69.9% | 67.6% |

Breaking these down by hour shows where the edge comes from. Almost all of it
falls in **17:00-18:00 New York time**, the daily rollover (`rollover.py`,
`hours_bb.py`, `hours.py`):

| BB fade, 30-minute contracts | discovery | validation | hold-out |
|---|---|---|---|
| BB20 3.0, 17-18 New York | 75.3% (441) | 75.2% (161) | 71.7% (99) |
| BB50 3.5, 17-18 New York | 87.1% (186) | 82.9% (76) | 85.7% (49) |
| BB20 3.0, every other hour from 07 UTC | 52.9% (3382) | 52.9% (1100) | 53.6% (582) |
| BB20 3.5, every other hour from 07 UTC | 56.0% (818) | 58.7% (254) | 53.7% (149) |

Of the rollover-hour trades, 318 out of 701 come in the first five minutes
(17:00-17:04), and those win 87%. The effect holds on each currency pair and
on each weekday. Gold has no trades in that hour because its market takes a
daily break then. The ML model found the same hour and nothing else: more
than half of its trades are in it.

## What this means

* Away from the rollover, nothing in this search reaches 60% out of sample.
  The best rules are 53-56%, which is at or just above break-even.
* Inside the rollover hour, a spike beyond the bands snaps back 70-85% of the
  time on Deriv's feed. This looks like a liquidity effect: spreads blow out
  at 5 pm New York, and the quoted price jumps and then comes back. Ticks
  thin out then too: gaps of up to 24 s, against 1 s at other times.
* **It is not known whether Deriv sells Rise/Fall contracts in that hour, or
  at what payout.** This server can't see Deriv's offerings. A broker that
  knows about the rollover may suspend contracts or cut the payout then. At
  a 1.5x payout, for example, break-even is 66.7%.
* There are only about 4-8 rollover trades a day across the four pairs.
* The rollover rule was found by looking at hours after the hold-out had been
  used. That makes it a hypothesis, not a result. It is now in its own
  forward test (`forward_test/round3`, `ROSTER=round3`).

## Files

| file | what it does |
|---|---|
| `fetch_deriv.py` | downloads Deriv 1-minute candles to `data/` (not committed) |
| `lab.py` | indicators, contract model, statistics, period bounds |
| `search.py` | the 116,640-combination grid; writes `results/grid_nextopen.json` (not committed) |
| `analyze.py` | ranks the grid on discovery and shows validation (`results/round3_*.txt`) |
| `finalcheck.py` | per-instrument and per-month results for the finalists, plus the one hold-out look (`results/finalists_holdout.txt`) |
| `ml.py`, `stab.py`, `hours.py` | the gradient-boosting model, its stability, and its trades by hour (`results/ml.txt`) |
| `hours_bb.py`, `rollover.py`, `rollover_min.py` | the hour breakdowns (`results/hours.txt`, `results/rollover.txt`) |

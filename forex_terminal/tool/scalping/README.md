# Scalping conditions — research and paper implementation

**Status: experimental paper observer, not a live bot. No profitability has been established.**

Research checked 17 November 2026. Base repository commit:
`4ce31242e5b155027c99266f847c4d879a246dc9`.

## What the evidence supports

| Source | Finding | Application here |
|---|---|---|
| [Linda Raschke interview, hosted on her own website](https://lindaraschke.net/wp-content/uploads/2026/03/raschke_pt2_0304.pdf) | Describes momentum followed by a pullback toward a moving average; she explicitly distinguishes studying market tendencies from a complete mechanical system. | Supports investigating trend-aligned pullbacks. It does not validate our one-minute rules or fixed-expiry contracts. |
| [IG: four scalping strategies](https://www.ig.com/en/trading-strategies/four-simple-scalping-trading-strategies-190131) | Illustrates short/long moving averages and RSI recoveries in the prevailing trend. | Basis for the two candidates below; our EMA convention, timeframe and precise trend test are adaptations. |
| [SMB's practitioner scalp sheet](https://www.smbtraining.com/blog/wp-content/uploads/2024/04/The-Fashionably-Late-Scalp-Cheat-Sheet.pdf) | A stock-market setup combines an EMA/VWAP cross with volume and momentum context. | Not implemented: Deriv close-only FX data does not supply the consolidated traded volume/order flow required to reproduce this stock setup. Its advertised statistics are not independently verified Deriv results. |
| [CME: liquidity and immediacy](https://www.cmegroup.com/education/courses/trading-and-analysis/liquidity-and-immediacy) | Spread, liquidity and access to execution matter. | A candle/tick outcome test cannot establish actual transaction costs or fills. |
| [Barber et al.: day-trading skill](https://faculty.haas.berkeley.edu/odean/papers/Day%20Traders/Day%20Trading%20Skill%20110523.pdf) | Historical stock-market data identifies persistent skill in a small subset, while most traders lose. | Evidence of some skilled traders is not proof of any particular indicator recipe, or that it transfers to Deriv. |
| [Deriv synthetic-index FAQ](https://deriv.com/eu/markets/derived-indices/synthetic-indices) | Warns that these generated markets lack an order book and observed patterns may be coincidental. | Restrict initial tests to real FX: EUR/USD or GBP/USD. |

There is no verified, universal set of “conditions used by successful traders” that can simply be copied and guaranteed to work. Education, practitioner examples, audited executions and independent out-of-sample evidence are different kinds of evidence.

## Precisely implemented candidates

Each uses **completed one-minute closes**, with at least 204 valid closes.

- **`trend-cross`:** EMA5 crosses above EMA20, price is above EMA200, and EMA200 is above its value three bars earlier. Signal long. Reverse all inequalities for a short.
- **`rsi-recovery`:** Wilder RSI14 crosses back above 30, while price and EMA200 slope satisfy the same upward trend filter. Signal long. A downward crossing of 70 with the inverse trend filter signals short.

These are frozen starting hypotheses, not optimized winners. They are tested separately; there is no cherry-picked automatic switching between them. Flat RSI returns 50. EMA starts at the first supplied close. Window length and starting history therefore affect its initialization.

## Contract model and controls

THEYE's existing adapter handles five-minute Rise/Fall contracts, not spot-FX scalps with discretionary stops/targets. This runner evaluates the entry hypotheses using a **five-minute fixed-expiry paper model**. That changes the payoff and invalidation logic, so it is not an exact replication of a CFD or futures scalp.

- No authentication, buy, sell, balance or private account calls. The transport accepts only public `ticks_history` messages and related data parameters.
- Signal is decided after the closed bar; the next distinct fresh tick provides the hypothetical entry. A signal expires after 10 seconds.
- A pending signal reserves the sole paper slot immediately. Maximum one pending/open paper exposure in the database.
- Initial illustrative balance: 1,000 units; hypothetical stake is the smaller of 1 unit and 0.25% of balance. No martingale.
- Stop new paper entries at 2% daily loss; the proposed stake must fit the remaining loss budget. Pause for 30 minutes after three consecutive losses.
- Ignore future, duplicate, invalid and more-than-10-second-old ticks. A gap over a minute boundary resets indicator warm-up.
- Expiry uses the first observed quote at/after the five-minute expiry, at most five seconds late. A tie loses in this model. A larger gap pauses observation and preserves the unresolved exposure instead of inventing a result.
- SQLite records signals, entries, settlements, refusals and state. Restarting with outstanding exposure pauses the run. Reconcile manually and use a fresh file for a new experiment; do not erase unresolved results to improve a score.
- The assumed **1.90x total payout** is an explicitly hypothetical scenario: a win nets 0.90 times the stake and a loss loses the stake. It is not a fetched Deriv payout. Break-even under this assumption is 52.63% before other costs.

There is **no spread/commission/news filter** claiming to operate here: this feed does not provide the required execution quotes or a verified economic calendar. Those inputs, real broker demo fills, contract availability, rate-limit handling and broker statement reconciliation are requirements for any later executable version.

The observer is intentionally separate from `forward_test/engine.py` so the frozen existing strategy roster/results are unchanged. It is also separate from Flutter's live execution code. The three previously reproduced live-adapter defects have **not** been fixed by adding this observer.

## Run

Python 3.10+; network observation also needs `websockets>=15,<16` (for inherited HTTP proxy support). TLS verification remains enabled. No API token is needed or read.

```bash
# From repository root: offline tests, no third-party dependency needed.
python -m unittest discover -s forex_terminal/tool/scalping -p 'test_*.py' -v

# Public data only; writes a local paper database. Does not place broker orders.
python forex_terminal/tool/scalping/paper.py --watch --seconds 60 \
  --strategy trend-cross --symbol frxEURUSD --database /tmp/eurusd-cross.sqlite

# Use a separate file to evaluate the other fixed hypothesis.
python forex_terminal/tool/scalping/paper.py --watch --seconds 60 \
  --strategy rsi-recovery --symbol frxGBPUSD --database /tmp/gbpusd-rsi.sqlite

# Offline replay: ticks CSV headers epoch,quote,received_at.
# Optional completed seed candles CSV headers epoch,close.
python forex_terminal/tool/scalping/paper.py --ticks-csv ticks.csv \
  --seed-csv candles.csv --database /tmp/replay.sqlite
```

`received_at` is mandatory in replay: historical tick timestamps alone cannot establish the delay a live runner would have experienced. Files are scoped to one strategy and symbol. Persistent gaps may mean a new contiguous warm-up takes 204 minutes. A short observation with no trade is not an error or performance evidence.

## Validation before any execution integration

1. Keep all tests passing, including timing, duplicate signals, restart exposure and missed expiry cases.
2. Gather fresh, chronological, out-of-sample observations; retain all rejected/missing data and record frozen parameters before the run. Report dependence between overlapping trades and selection across candidates.
3. Verify executable contract durations and quotes for the owner's registered app/account. Use actual demo fills/payouts and broker statement reconciliation to measure expectancy, drawdown and latency.
4. Fix the existing live adapter's order-limit race and settlement recovery issues. Do not use this module to bypass them or the terminal's practice gate.
5. Do not label a sample “ready” merely because it is profitable or reaches 200 trades; require evidence net of actual costs and uncertainty for the chosen market, setup and period.

## Files

- `strategies.py`: deterministic, closed-bar signal functions.
- `paper.py`: persisted public-data paper observer and CSV replay CLI.
- `test_scalping.py`: signal, timing, transport and risk regression tests.

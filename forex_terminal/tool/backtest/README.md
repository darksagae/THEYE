# Strategy research

Two questions, kept apart on purpose:

1. **History** (`tool/backtest`): which Rise/Fall strategies would have
   beaten the payout on real 1-minute prices? Dukascopy bars, March–August
   2026, five instruments. Choices are made on March–June only and judged on
   July–August, which they never saw.
2. **Live** (`tool/forward_test`): do the survivors keep working on Deriv's
   own price feed, on ticks that did not exist when they were chosen?

Neither buys anything. The terminal's practice gate (200 profitable practice
trades before a live order) is the third and last test.

```bash
cd tool/backtest
python3 fetch.py EURUSD,GBPUSD,USDJPY,AUDUSD,XAUUSD 2026-03-02 2026-08-28
python3 backtest.py 1,5,15 && python3 summarise.py 1-5-15   # round 1
python3 develop.py                                           # round 2

cd ../forward_test
python3 engine.py results &        # runs until stopped, reconnects itself
python3 report.py results
```

Contract model everywhere: the entry is the first price after the signal,
the exit the last price at or before expiry, and a Rise wins only if the exit
is strictly higher (a Fall only if strictly lower). An unchanged price loses.
One contract per strategy, instrument and duration at a time.

`results_round1.txt` and `results_round2.txt` are the outputs these produced.

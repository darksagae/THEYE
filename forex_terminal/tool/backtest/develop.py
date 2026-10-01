"""Round 2: build stronger candidates inside the one family that showed an
edge (short-term reversal), choose on March-June ONLY, then judge on
July-August, which the choice never saw."""
import numpy as np, backtest as B

data = {s: B.load(s) for s in B.SYMS}


def candidates(d):
    c, h, l, t = d['c'], d['h'], d['l'], d['t']
    hour = (t // 3600) % 24
    out = {}
    rs = {n: B.rsi(c, n) for n in (2, 7, 14)}
    for n, lo, hi in ((14, 30, 70), (14, 25, 75), (14, 20, 80), (7, 20, 80), (7, 15, 85), (2, 10, 90), (2, 5, 95)):
        out[f'RSI{n} {lo}/{hi}'] = np.where(rs[n] < lo, 1, np.where(rs[n] > hi, -1, 0))
    m20 = B.sma(c, 20); sd = B.rolling_std(c, 20)
    for k in (2.0, 2.5, 3.0):
        out[f'BB20 {k} reversal'] = np.where(c < m20 - k * sd, 1, np.where(c > m20 + k * sd, -1, 0))
    bb = out['BB20 2.0 reversal']; r14 = out['RSI14 30/70']
    out['RSI14 30/70 + BB20 2'] = np.where(bb == r14, bb, 0)
    out['RSI7 20/80 + BB20 2.5'] = np.where(out['RSI7 20/80'] == out['BB20 2.5 reversal'], out['RSI7 20/80'], 0)
    # Volatility filter: skip the bar if its range is the largest in an hour
    # (a news spike tends to keep going rather than snap back).
    rng = h - l; big = rng >= B.rolling_max(np.nan_to_num(rng), 60)
    out['RSI14 30/70, no spike bars'] = np.where(big, 0, r14)
    out['BB20 2 , no spike bars'] = np.where(big, 0, bb)
    # Sessions (UTC).
    asia = (hour >= 0) & (hour < 7); europe = (hour >= 7) & (hour < 12)
    us = (hour >= 12) & (hour < 17); late = (hour >= 17)
    for name, mask in (('Asia 00-07', asia), ('Europe 07-12', europe), ('US 12-17', us), ('Late 17-24', late)):
        out[f'RSI14 30/70 [{name}]'] = np.where(mask, r14, 0)
        out[f'BB20 2 [{name}]'] = np.where(mask, bb, 0)
    return {k: np.nan_to_num(v).astype(int) for k, v in out.items()}


sigs = {s: candidates(data[s]) for s in B.SYMS}
names = list(next(iter(sigs.values())).keys())
BE = 1 / 1.90

for H in (5, 15):
    rows = []
    for name in names:
        ins, oos, per = [], [], {}
        for s in B.SYMS:
            d = data[s]; n = len(d['c']); split = int(n * 2 / 3)
            i_ = [1 if o == 1 else 0 for o in B.run(d, sigs[s][name], H, 60, split)]
            o_ = [1 if o == 1 else 0 for o in B.run(d, sigs[s][name], H, split, n)]
            ins += i_; oos += o_; per[s] = (i_, o_)
        rows.append((name, ins, oos, per))
    print(f'\n===== {H}-minute: ranked on MARCH-JUNE only; JULY-AUGUST shown alongside =====')
    print(f"{'candidate':32} {'in n':>6} {'in win%':>7} {'z>BE':>5} | {'out n':>6} {'out win%':>8} {'z>BE':>5} {'$/100 out':>9}")
    rows.sort(key=lambda r: -(sum(r[1]) / max(len(r[1]), 1)))
    for name, ins, oos, per in rows:
        if len(ins) < 500: continue
        pi = sum(ins) / len(ins); po = sum(oos) / max(len(oos), 1)
        zi = (pi - BE) / (BE * (1 - BE) / len(ins)) ** .5
        zo = (po - BE) / (BE * (1 - BE) / max(len(oos), 1)) ** .5
        print(f'{name:32} {len(ins):6d} {pi*100:7.2f} {zi:5.1f} | {len(oos):6d} {po*100:8.2f} {zo:5.1f} {(po*0.9-(1-po))*100:9.2f}')
    # Per-instrument view of the top three, to see where any edge lives.
    print('  top 3 by instrument (in -> out):')
    for name, ins, oos, per in rows[:3]:
        print('   ', name, ' | '.join(f"{s[:6]} {sum(a)/max(len(a),1)*100:.1f}->{sum(b)/max(len(b),1)*100:.1f}" for s, (a, b) in per.items()))

"""Summarise backtest results; simulate staking plans."""
import json, math, sys
import numpy as np

H_TAG = sys.argv[1] if len(sys.argv) > 1 else '1-5-15'
R = json.load(open(f'results_H{H_TAG}.json'))
BE = {p: 1 / p for p in (1.95, 1.90, 1.85)}


def summ(outs):
    n = len(outs)
    w = sum(1 for o in outs if o == 1)
    t = sum(1 for o in outs if o == 2)
    return n, w, t


def z_vs(p, n, be):
    return (p - be) / math.sqrt(be * (1 - be) / n) if n else float('nan')


def z_vs_half(p, n):
    return (p - 0.5) / math.sqrt(0.25 / n) if n else float('nan')


print('Data:')
seen = set()
for r in R:
    if r['sym'] not in seen:
        seen.add(r['sym'])
        print(f"  {r['sym']}: {r['span'][0]} .. {r['span'][1]}, out-of-sample from {r['span'][2]}")

for H in sorted({r['H'] for r in R}):
    print(f'\n==== {H}-minute contracts: all five instruments pooled ====')
    print(f"{'strategy':36} {'trades':>7} {'win%':>6} {'ties%':>6} {'in%':>6} {'out%':>6} {'z vs 50%':>8} {'$/100 @1.90':>11}")
    rows = []
    for name in dict.fromkeys(r['strategy'] for r in R):
        ins = [o for r in R if r['H'] == H and r['strategy'] == name for o in r['ins']]
        oos = [o for r in R if r['H'] == H and r['strategy'] == name for o in r['oos']]
        n, w, t = summ(ins + oos)
        ni, wi, _ = summ(ins); no, wo, _ = summ(oos)
        p = w / n
        net = (w * 0.90 - (n - w)) / n * 100
        rows.append((name, n, p, t / n, wi / ni, wo / no, z_vs_half(p, n), net))
    for row in sorted(rows, key=lambda x: -x[2]):
        name, n, p, tie, pi, po, z, net = row
        print(f'{name:36} {n:7d} {p*100:6.2f} {tie*100:6.2f} {pi*100:6.2f} {po*100:6.2f} {z:8.2f} {net:11.2f}')

    # The honest test of "find the best one and trade it": pick each
    # instrument's best strategy on the first two thirds, then trade it on
    # the last third it has never seen.
    print(f'\n  Best in-sample per instrument, then traded out-of-sample ({H} min):')
    for sym in dict.fromkeys(r['sym'] for r in R):
        cand = [r for r in R if r['H'] == H and r['sym'] == sym and len(r['ins']) >= 300
                and 'baseline' not in r['strategy']]
        if not cand:
            continue
        best = max(cand, key=lambda r: summ(r['ins'])[1] / len(r['ins']))
        ni, wi, _ = summ(best['ins']); no, wo, _ = summ(best['oos'])
        print(f"   {sym}: {best['strategy']:34} in {wi/ni*100:5.2f}% ({ni})  ->  out {wo/max(no,1)*100:5.2f}% ({no})")

# Count how many (strategy, instrument, horizon) cells beat break-even with
# statistical confidence, in-sample AND out-of-sample.
print('\n==== Cells beating 52.63% (1.90x break-even) ====')
cells = [r for r in R if 'baseline' not in r['strategy']]
beat_in = [r for r in cells if len(r['ins']) >= 300 and summ(r['ins'])[1] / len(r['ins']) > BE[1.90]]
beat_both = [r for r in beat_in if len(r['oos']) >= 150 and summ(r['oos'])[1] / len(r['oos']) > BE[1.90]]
sig_both = [r for r in beat_both
            if z_vs(summ(r['ins'])[1] / len(r['ins']), len(r['ins']), BE[1.90]) > 1.96
            and z_vs(summ(r['oos'])[1] / len(r['oos']), len(r['oos']), BE[1.90]) > 1.96]
print(f'  cells tested: {len(cells)}')
print(f'  above break-even in-sample: {len(beat_in)}')
print(f'  ... and still above out-of-sample: {len(beat_both)}')
for r in beat_both:
    ni, wi, _ = summ(r['ins']); no, wo, _ = summ(r['oos'])
    print(f"     {r['sym']} {r['H']}m {r['strategy']}: in {wi/ni*100:.2f}% ({ni}) out {wo/no*100:.2f}% ({no})")
print(f'  ... and significantly so (z>1.96) in both halves: {len(sig_both)}')

# ------------------------------------------------------------- staking plans
rng = np.random.default_rng(1)
print('\n==== Staking plans, $1,000 account, 1.90x payout, 2,000 trades, 20,000 runs ====')


def flat(p, frac=0.01, trades=2000, runs=20000):
    wins = rng.random((runs, trades)) < p
    bal = np.full(runs, 1000.0)
    for k in range(trades):
        stake = np.maximum(bal * frac, 0.35)
        stake = np.where(bal >= 0.35, stake, 0)
        bal += np.where(wins[:, k], stake * 0.90, -stake)
    return bal


def martingale(p, base=1.0, trades=2000, runs=20000):
    wins = rng.random((runs, trades)) < p
    bal = np.full(runs, 1000.0); lost = np.zeros(runs); dead = np.zeros(runs, bool)
    for k in range(trades):
        # Stake enough that one win recovers the streak's losses plus a base win.
        stake = (lost + base * 0.90) / 0.90
        dead |= stake > bal
        stake = np.where(dead, 0, stake)
        w = wins[:, k]
        bal += np.where(w, stake * 0.90, -stake)
        lost = np.where(w | dead, 0, lost + stake)
    return bal, dead


for p in (0.50, 0.52, 0.5263, 0.54):
    f = flat(p)
    m, dead = martingale(p)
    print(f'  true win rate {p*100:5.2f}%:  flat 1% stake -> median ${np.median(f):7.0f}, '
          f'{(f < 1000).mean()*100:5.1f}% end below start | '
          f'martingale $1 base -> {dead.mean()*100:5.1f}% wiped out, median ${np.median(m):7.0f}')

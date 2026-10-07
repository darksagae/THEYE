"""Rank round-3 grid rules on DISCOVERY, then show what they did on VALIDATION.

The HOLDOUT column is printed only with --holdout, for finalists chosen
before it is looked at.
"""
import json, sys, numpy as np
import lab as L

MIN_N = int(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1].isdigit() else 150
SHOW_HOLD = '--holdout' in sys.argv

GRID = next((a for a in sys.argv[1:] if a.endswith('.json')), 'results/grid_nextopen.json')
rows = json.load(open(GRID))
print(GRID)
print(f'{len(rows)} rule x horizon combinations tested. Break-even {L.BE:.1%}.\n')


def pct(w, n): return w / n if n else float('nan')


ok = [r for r in rows if r[7][0][1] >= MIN_N]
print(f'with >= {MIN_N} discovery trades: {len(ok)}')
for thr in (0.55, 0.60, 0.65, 0.70):
    hit = [r for r in ok if pct(*r[7][0]) >= thr]
    vn = [r for r in hit if r[7][1][1] >= 30]
    vk = [r for r in vn if pct(*r[7][1]) >= thr]
    vb = [r for r in vn if pct(*r[7][1]) > L.BE]
    print(f'  discovery win >= {thr:.0%}: {len(hit):6d}   of those with >=30 validation trades: '
          f'{len(vn):5d}, still >= {thr:.0%}: {len(vk):4d}, still above break-even: {len(vb):4d}')

# expected number of rules >= 60% by luck alone if every rule were a coin flip
from math import erf, sqrt
ns = np.array([r[7][0][1] for r in ok])
p_luck = 0.5 * (1 - np.array([erf(((0.60 - 0.5) / sqrt(0.25 / n)) / sqrt(2)) for n in ns]))
print(f'  (if all {len(ok)} were pure coin flips, about {p_luck.sum():.0f} would show >= 60% by luck)\n')

key = lambda r: L.wilson(*r[7][0])[0]
ok.sort(key=key, reverse=True)
hdr = f'{"trigger":24s} {"sess":8s} {"regime":9s} {"vol":8s} {"htf":4s} {"spk":3s} {"H":>3s} | {"disc":>14s} {"lowCI":>6s} | {"valid":>14s} {"z":>5s}'
if SHOW_HOLD: hdr += f' | {"holdout":>14s}'
print('Top 40 by discovery Wilson lower bound:')
print(hdr)
for r in ok[:40]:
    tg, se, rg, vo, hf, sp, H, res = r
    (wd, nd), (wv, nv), (wh, nh) = res
    s = (f'{tg:24s} {se:8s} {rg:9s} {vo:8s} {hf:4s} {"y" if sp else "-":3s} {H:3d} | '
         f'{wd:5d}/{nd:5d} {pct(wd, nd):5.1%} {L.wilson(wd, nd)[0]:6.1%} | '
         f'{wv:5d}/{nv:5d} {pct(wv, nv):5.1%} {L.z_be(wv, nv):5.1f}')
    if SHOW_HOLD: s += f' | {wh:5d}/{nh:5d} {pct(wh, nh):5.1%}'
    print(s)

# discovery -> validation correlation over all rules with decent samples
both = [r for r in ok if r[7][1][1] >= 100]
d = np.array([pct(*r[7][0]) for r in both]); v = np.array([pct(*r[7][1]) for r in both])
print(f'\nAcross {len(both)} rules with >=100 validation trades: corr(discovery win%, validation win%) = {np.corrcoef(d, v)[0, 1]:.2f}')
for lo, hi in ((0, .5), (.5, .526), (.526, .55), (.55, .6), (.6, 1.01)):
    m = (d >= lo) & (d < hi)
    if m.sum(): print(f'  discovery {lo:.1%}-{hi:.1%}: {m.sum():6d} rules, mean validation win {v[m].mean():.1%}')

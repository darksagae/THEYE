"""Per-instrument and per-month breakdown of the round-3 finalists.

Finalists were fixed from DISCOVERY + VALIDATION only (see README). The
HOLDOUT column is filled in only with --holdout; that is done once.
"""
import json, sys, time, numpy as np
import lab as L
import search as S

FINALISTS = [  # (trigger, session, regime, vol, htf, spike, H)
    ('BB20x3.5', 'notAsia', 'any', 'any', 'any', False, 15),
    ('BB20x3.5', 'notAsia', 'any', 'any', 'any', False, 30),
    ('BB50x3.5', 'notAsia', 'any', 'any', 'any', False, 15),
    ('BB50x3.5', 'notAsia', 'any', 'any', 'any', False, 30),
    ('BB20x3.5', 'all', 'any', 'any', 'any', False, 15),
]
HOLD = '--holdout' in sys.argv
NP = 3 if HOLD else 2


def trades(F, d, rule, lo, hi):
    """Each trade of `rule` in bars lo..hi as (entry index, win)."""
    tg, se, rg, vo, hf, sp, H = rule
    dirn = F['T'][tg]
    m = (dirn != 0) & F['sess'][se]
    if rg != 'any': m &= F[rg]
    if vo != 'any': m &= F[vo]
    if hf != 'any': m &= S.htf_mask(F, hf, dirn)
    if sp: m &= ~F['spike']
    out = []; nxt = lo
    for i in np.nonzero(m)[0]:
        if i < nxt or i < lo: continue
        if i >= hi - H: break
        if d['t'][i + H] - d['t'][i] != 60 * H: continue
        out.append((i, int(dirn[i] * (d['c'][i + H] - d['o'][i + 1]) > 0))); nxt = i + H
    return out


def fmt(w, n): return f'{w:4d}/{n:4d} {w / n:5.1%}' if n else '   -/   -     -'


def main():
    syms = [s for s in L.SYMS if __import__('os').path.exists(f'data/{s}.npz')]
    data = {s: L.load(s) for s in syms}
    feats = {s: S.features(data[s]) for s in syms}
    bounds = {s: L.period_bounds(data[s]['t']) for s in syms}
    names = ['discovery', 'validation', 'HOLDOUT'][:NP]
    for rule in FINALISTS:
        print('\n' + ' '.join(map(str, rule)))
        print(f'  {"":10s} ' + ' | '.join(f'{p:>16s}' for p in names))
        tot = [[0, 0] for _ in range(NP)]
        months = {}
        for s in syms:
            cells = []
            for p in range(NP):
                tr = trades(feats[s], data[s], rule, *bounds[s][p])
                w = sum(x[1] for x in tr); n = len(tr)
                tot[p][0] += w; tot[p][1] += n; cells.append(fmt(w, n))
                for i, win in tr:
                    mo = time.strftime('%Y-%m', time.gmtime(data[s]['t'][i]))
                    a = months.setdefault(mo, [0, 0]); a[0] += win; a[1] += 1
            print(f'  {s[3:]:10s} ' + ' | '.join(cells))
        print(f'  {"ALL":10s} ' + ' | '.join(fmt(*x) for x in tot)
              + '   z vs BE: ' + ' '.join(f'{L.z_be(*x):.1f}' for x in tot))
        print('  by month: ' + '  '.join(f'{m[5:]}:{w / n:.0%}({n})' for m, (w, n) in sorted(months.items())))


if __name__ == '__main__':
    main()

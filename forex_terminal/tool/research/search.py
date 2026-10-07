"""Round 3: a wide, pre-registered grid of rule-based Rise/Fall strategies.

Every combination below is fixed before looking at results. A rule is applied
to all instruments at once (no per-instrument tuning). Rules are ranked on the
DISCOVERY period only; the top of that ranking is then checked on VALIDATION.
The HOLDOUT period is not touched here.

Output: results/grid_<H>.npz-free text tables in results/round3.txt
"""
import itertools, json, math, sys, time, numpy as np
import lab as L
from numba import njit

HS = [1, 2, 3, 5, 10, 15, 30, 60]
OUT = 'results/grid_nextopen.json'


@njit(cache=True)
def run_sparse(t, c, idx, dirn, H, lo, hi, o):
    """Greedy one-at-a-time over candidate bars idx (sorted). Returns wins, n.
    Entry is the open of the next minute (the first tick after the signal bar
    closes, as on Deriv); exit is the close of minute i+H."""
    w = 0; n = 0; nxt = lo
    for j in range(len(idx)):
        i = idx[j]
        if i < nxt or i < lo: continue
        if i >= hi - H: break
        if t[i + H] - t[i] != 60 * H: continue
        mv = c[i + H] - o[i + 1]
        if dirn[j] * mv > 0: w += 1
        n += 1; nxt = i + H
    return w, n


def htf_rsi(t, c, minutes, n=14):
    """RSI(n) of completed `minutes`-bars, known at the close of each minute."""
    end = ((t + 60) % (60 * minutes)) == 0          # minute i closes a bucket
    pos = np.nonzero(end)[0]
    r = L.rsi(c[pos].copy(), n)
    out = np.full(len(c), 50.0)
    k = np.searchsorted(pos, np.arange(len(c)), side='right') - 1
    ok = k >= 0
    out[ok] = r[k[ok]]
    return out


def features(d):
    t, o, h, l, c = d['t'], d['o'], d['h'], d['l'], d['c']
    hour = (t // 3600) % 24
    F = {}
    tr = np.maximum(h - l, np.abs(h - np.r_[c[0], c[:-1]]))
    atr = L.sma(tr, 14)
    atr_med = L.sma(np.nan_to_num(atr), 1440)
    F['vol_low'] = atr < 0.8 * atr_med
    F['vol_high'] = atr > 1.25 * atr_med
    ax = L.adx(h, l, c, 14)
    F['ranging'] = ax < 20
    F['trending'] = ax > 25
    F['sess'] = {
        'all': np.ones(len(c), bool),
        'notAsia': hour >= 7,
        'EU': (hour >= 7) & (hour < 12),
        'US': (hour >= 12) & (hour < 17),
        'EU+US': (hour >= 7) & (hour < 17),
        'overlap': (hour >= 12) & (hour < 16),
    }
    F['h15'] = htf_rsi(t, c, 15)
    F['h60'] = htf_rsi(t, c, 60)
    rng = h - l
    F['spike'] = rng >= np.nan_to_num(L.rmax(np.nan_to_num(rng), 60))
    # ---- triggers: (name, direction array in {-1,0,1})
    T = {}
    for n, lv in ((2, (5, 10)), (3, (5, 10, 15)), (5, (10, 15, 20)), (7, (10, 15, 20)), (14, (15, 20, 25, 30))):
        r = L.rsi(c, n)
        for lo in lv:
            T[f'RSI{n}<{lo}'] = np.where(r < lo, 1, np.where(r > 100 - lo, -1, 0))
    for n in (20, 50):
        m, sd = L.sma(c, n), L.rstd(c, n)
        for k in (2.0, 2.5, 3.0, 3.5):
            z = (c - m) / np.where(sd == 0, np.nan, sd)
            T[f'BB{n}x{k}'] = np.where(z < -k, 1, np.where(z > k, -1, 0))
    col = np.sign(c - o)
    for m_ in (4, 5, 6, 7):
        up = np.ones(len(c), bool); dn = np.ones(len(c), bool)
        for j in range(m_):
            up &= np.r_[np.zeros(j, bool), col[:len(c) - j] > 0]
            dn &= np.r_[np.zeros(j, bool), col[:len(c) - j] < 0]
        T[f'{m_}same->fade'] = np.where(up, -1, np.where(dn, 1, 0))
        T[f'{m_}same->follow'] = np.where(up, 1, np.where(dn, -1, 0))
    for k_ in (5, 15):
        mv = c - L.lag(c, k_)
        for a in (2.0, 3.0, 4.0):
            big = np.abs(mv) > a * atr
            T[f'move{k_}>{a}atr fade'] = np.where(big, -np.sign(mv), 0)
            T[f'move{k_}>{a}atr follow'] = np.where(big, np.sign(mv), 0)
    hh, ll = L.rmax(h, 60), L.rmin(l, 60)
    T['break60 follow'] = np.where(c > L.lag(hh, 1), 1, np.where(c < L.lag(ll, 1), -1, 0))
    T['break60 fade'] = -T['break60 follow']
    F['T'] = {k: np.nan_to_num(v).astype(np.int8) for k, v in T.items()}
    return F


def htf_mask(F, key, dirn_arr):
    if key == 'any': return np.ones(len(dirn_arr), bool)
    r = F[key]
    # agree: higher timeframe also stretched the same way (buy when it is low too)
    return np.where(dirn_arr > 0, r < 45, np.where(dirn_arr < 0, r > 55, False))


def main():
    syms = [s for s in L.SYMS if __import__('os').path.exists(f'data/{s}.npz')]
    print('instruments:', syms, flush=True)
    data, feats, bounds = {}, {}, {}
    for s in syms:
        t0 = time.time()
        data[s] = L.load(s); feats[s] = features(data[s]); bounds[s] = L.period_bounds(data[s]['t'])
        print(s, 'features', round(time.time() - t0, 1), 's', flush=True)
    trig = list(feats[syms[0]]['T'].keys())
    sess = list(feats[syms[0]]['sess'].keys())
    regs = ['any', 'ranging', 'trending']
    vols = ['any', 'vol_low', 'vol_high']
    htfs = ['any', 'h15', 'h60']
    spikes = [False, True]
    combos = list(itertools.product(trig, sess, regs, vols, htfs, spikes))
    print('rule combinations:', len(combos), 'x horizons', len(HS), '=', len(combos) * len(HS), flush=True)
    rows = []
    t0 = time.time()
    for ci, (tg, se, rg, vo, hf, sp) in enumerate(combos):
        per = {}
        for s in syms:
            F = feats[s]; d = data[s]
            dirn = F['T'][tg]
            m = (dirn != 0) & F['sess'][se]
            if rg != 'any': m &= F[rg]
            if vo != 'any': m &= F[vo]
            if hf != 'any': m &= htf_mask(F, hf, dirn)
            if sp: m &= ~F['spike']
            idx = np.nonzero(m)[0]
            per[s] = (idx, dirn[idx].astype(np.int64))
        for H in HS:
            res = []
            for p in range(3):
                w = n = 0
                for s in syms:
                    lo, hi = bounds[s][p]
                    idx, dr = per[s]
                    a, b = run_sparse(data[s]['t'], data[s]['c'], idx, dr, H, lo, hi, data[s]['o'])
                    w += a; n += b
                res.append((w, n))
            rows.append((tg, se, rg, vo, hf, sp, H, res))
        if ci % 2000 == 0:
            print(f'{ci}/{len(combos)}  {time.time() - t0:.0f}s', flush=True)
    json.dump(rows, open(OUT, 'w'))
    print('done', len(rows), 'rows', round(time.time() - t0), 's')


if __name__ == '__main__':
    main()

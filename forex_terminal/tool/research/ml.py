"""Round 3b: can a model find a 60-70% Rise/Fall signal the rules missed?

Gradient-boosted trees on 17 features known at the close of each minute,
predicting whether the price H minutes after the next open is higher. Trained
on DISCOVERY only; the probability threshold for trading is chosen on
VALIDATION; HOLDOUT is scored once with that threshold. One contract per
instrument at a time, same model as everywhere else.

    python3 ml.py [H]
"""
import sys, numpy as np
from sklearn.ensemble import HistGradientBoostingClassifier
import lab as L
import search as S

H = int(sys.argv[1]) if len(sys.argv) > 1 else 15


def feats(d):
    t, o, h, l, c = d['t'], d['o'], d['h'], d['l'], d['c']
    tr = np.maximum(h - l, np.abs(h - np.r_[c[0], c[:-1]]))
    atr = L.sma(tr, 14); atr = np.where(atr > 0, atr, np.nan)
    X = [L.rsi(c, 2), L.rsi(c, 7), L.rsi(c, 14)]
    for n in (20, 50):
        sd = L.rstd(c, n); X.append((c - L.sma(c, n)) / np.where(sd > 0, sd, np.nan))
    for k in (1, 5, 15, 60):
        X.append((c - L.lag(c, k)) / atr)
    X.append(atr / L.sma(np.nan_to_num(atr), 1440))
    X.append(L.adx(h, l, c, 14))
    X.append(S.htf_rsi(t, c, 15)); X.append(S.htf_rsi(t, c, 60))
    X.append((L.rmax(h, 60) - c) / atr); X.append((c - L.rmin(l, 60)) / atr)
    X.append((c - o) / atr)
    X.append(((t // 3600) % 24).astype(float))
    X = np.column_stack(X)
    ok = np.zeros(len(c), bool); y = np.zeros(len(c), np.int8)
    ok[:-H - 1] = (t[H:-1] - t[:-H - 1]) == 60 * H
    y[:-H - 1] = c[H:-1] > o[1:-H]
    ok &= np.isfinite(X).all(axis=1)
    return X, y, ok


def trade(t, c, o, p, thr, lo, hi):
    """Greedy one-at-a-time: Rise if p >= thr, Fall if p <= 1 - thr."""
    w = n = 0; i = lo
    while i < hi - H - 1:
        s = 1 if p[i] >= thr else -1 if p[i] <= 1 - thr else 0
        if s and t[i + H] - t[i] == 60 * H:
            w += s * (c[i + H] - o[i + 1]) > 0; n += 1; i += H
        else:
            i += 1
    return w, n


def main():
    syms = L.SYMS
    D = {s: L.load(s) for s in syms}
    F = {s: feats(D[s]) for s in syms}
    B = {s: L.period_bounds(D[s]['t']) for s in syms}
    Xtr = np.vstack([F[s][0][B[s][0][0]:B[s][0][1] - H - 1][F[s][2][B[s][0][0]:B[s][0][1] - H - 1]] for s in syms])
    ytr = np.concatenate([F[s][1][B[s][0][0]:B[s][0][1] - H - 1][F[s][2][B[s][0][0]:B[s][0][1] - H - 1]] for s in syms])
    print(f'H={H}: training on {len(ytr)} discovery minutes, base rate up {ytr.mean():.1%}', flush=True)
    m = HistGradientBoostingClassifier(max_iter=300, learning_rate=0.05, max_leaf_nodes=31,
                                       min_samples_leaf=500, l2_regularization=1.0, random_state=1)
    m.fit(Xtr, ytr)
    P = {}
    for s in syms:
        X, y, ok = F[s]; p = np.full(len(y), 0.5)
        p[ok] = m.predict_proba(X[ok])[:, 1]; P[s] = p
    names = ['discovery (in-sample)', 'validation', 'HOLDOUT']
    best = None
    print(f'{"threshold":>9s} ' + ' | '.join(f'{x:>24s}' for x in names[:2]))
    for thr in (0.52, 0.54, 0.56, 0.58, 0.60, 0.62, 0.65, 0.70):
        cells = []
        for per in (0, 1):
            w = n = 0
            for s in syms:
                a, b = trade(D[s]['t'], D[s]['c'], D[s]['o'], P[s], thr, *B[s][per]); w += a; n += b
            cells.append((w, n))
        (wv, nv) = cells[1]
        print(f'{thr:9.2f} ' + ' | '.join(f'{w:6d}/{n:6d} {w / n if n else 0:6.1%}      ' for w, n in cells))
        if nv >= 100 and (best is None or L.wilson(wv, nv)[0] > best[1]):
            best = (thr, L.wilson(wv, nv)[0])
    thr = best[0]
    w = n = 0
    for s in syms:
        a, b = trade(D[s]['t'], D[s]['c'], D[s]['o'], P[s], thr, *B[s][2]); w += a; n += b
    print(f'threshold chosen on validation: {thr}  ->  HOLDOUT {w}/{n} = {w / n if n else 0:.1%}  z vs BE {L.z_be(w, n):.1f}')


if __name__ == '__main__':
    main()

"""Freeze the ML models (results/model_H*.pkl) and show their validation and
hold-out results by instrument and month at p >= 0.70."""
import sys, time, pickle, numpy as np, lab as L, search as S, ml
from sklearn.ensemble import HistGradientBoostingClassifier
for H in (15, 30):
    ml.H = H
    D = {s: L.load(s) for s in L.SYMS}; F = {s: ml.feats(D[s]) for s in L.SYMS}; B = {s: L.period_bounds(D[s]['t']) for s in L.SYMS}
    sl = lambda s: slice(B[s][0][0], B[s][0][1] - H - 1)
    Xtr = np.vstack([F[s][0][sl(s)][F[s][2][sl(s)]] for s in L.SYMS]); ytr = np.concatenate([F[s][1][sl(s)][F[s][2][sl(s)]] for s in L.SYMS])
    m = HistGradientBoostingClassifier(max_iter=300, learning_rate=0.05, max_leaf_nodes=31, min_samples_leaf=500, l2_regularization=1.0, random_state=1).fit(Xtr, ytr)
    pickle.dump(m, open(f'results/model_H{H}.pkl', 'wb'))
    print(f'\n=== H={H}, threshold 0.70: validation + HOLDOUT ===')
    months = {}; bbo = [0, 0]
    for s in L.SYMS:
        X, y, ok = F[s]; p = np.full(len(y), .5); p[ok] = m.predict_proba(X[ok])[:, 1]
        d = D[s]; bb = S.features(d)['T']['BB20x3.5']
        cells = []
        for per in (1, 2):
            lo, hi = B[s][per]; i = lo; w = n = 0
            while i < hi - H - 1:
                sg = 1 if p[i] >= .7 else -1 if p[i] <= .3 else 0
                if sg and d['t'][i + H] - d['t'][i] == 60 * H:
                    win = sg * (d['c'][i + H] - d['o'][i + 1]) > 0; w += win; n += 1
                    mo = time.strftime('%m', time.gmtime(d['t'][i])); a = months.setdefault(mo, [0, 0]); a[0] += win; a[1] += 1
                    bbo[0] += bb[i] == sg; bbo[1] += 1
                    i += H
                else: i += 1
            cells.append(f'{w:3d}/{n:3d} {w/max(n,1):5.1%}')
        print(f'  {s[3:]:7s} val {cells[0]}   HOLD {cells[1]}')
    print('  by month:', '  '.join(f'{k}:{w/n:.0%}({n})' for k, (w, n) in sorted(months.items())))
    print(f'  trades that are also a BB20 3.5 signal: {bbo[0]}/{bbo[1]}')

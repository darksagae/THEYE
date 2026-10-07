"""Trades of the frozen ML models by UTC hour, July onwards."""
import pickle, time, numpy as np, lab as L, ml
from collections import Counter
for H in (15, 30):
    ml.H = H; m = pickle.load(open(f'results/model_H{H}.pkl', 'rb'))
    hrs = Counter(); hw = Counter(); feat = []
    for s in L.SYMS:
        d = L.load(s); X, y, ok = ml.feats(d); p = np.full(len(y), .5); p[ok] = m.predict_proba(X[ok])[:, 1]
        lo = L.period_bounds(d['t'])[1][0]; i = lo
        while i < len(y) - H - 1:
            sg = 1 if p[i] >= .7 else -1 if p[i] <= .3 else 0
            if sg and d['t'][i + H] - d['t'][i] == 60 * H:
                h = int(d['t'][i] // 3600 % 24); hrs[h] += 1; hw[h] += sg * (d['c'][i + H] - d['o'][i + 1]) > 0
                feat.append((sg, X[i, 3], X[i, 5], X[i, 2])); i += H
            else: i += 1
    print(f'H={H} trades by UTC hour (Jul-Oct):', ' '.join(f'{h:02d}:{hrs[h]}/{hw[h]/max(hrs[h],1):.0%}' for h in range(24) if hrs[h]))
    f = np.array(feat); print('   Rise share', (f[:,0]>0).mean().round(2), ' median BB20 z (x direction)', np.median(f[:,0]*f[:,1]).round(2), ' median 1-min move/ATR (x dir)', np.median(f[:,0]*f[:,2]).round(2), ' median RSI14', np.median(f[:,3]).round(1))

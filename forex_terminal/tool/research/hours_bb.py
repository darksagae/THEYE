import time, numpy as np, lab as L, search as S, finalcheck as FC
from collections import Counter
for H in (15, 30):
    n = Counter(); w = Counter()
    for s in L.SYMS:
        d = L.load(s); F = S.features(d)
        for i, win in FC.trades(F, d, ('BB20x3.5', 'notAsia', 'any', 'any', 'any', False, H), 60, len(d['t'])):
            h = int(d['t'][i] // 3600 % 24); n[h] += 1; w[h] += win
    tot = lambda hs: (sum(w[h] for h in hs), sum(n[h] for h in hs))
    print(f'BB20 3.5 notAsia H={H}, all periods:', ' '.join(f'{h:02d}:{n[h]}/{w[h]/max(n[h],1):.0%}' for h in range(7, 24)))
    for lab, hs in (('07-20', range(7, 20)), ('20-24', range(20, 24)), ('21 only', [21])):
        a, b = tot(hs); print(f'   {lab:8s} {a}/{b} = {a/b:.1%}  z {L.z_be(a,b):.1f}')

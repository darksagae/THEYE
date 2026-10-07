import numpy as np, lab as L, search as S, finalcheck as FC, rollover as R
from collections import Counter
n = Counter(); w = Counter(); sym = Counter(); symw = Counter(); dow = Counter(); doww = Counter()
for s in L.SYMS:
    d = L.load(s); F = S.features(d); nyh = R.ny_hours(d['t'])
    F['sess']['ny17'] = nyh == 17
    for i, win in FC.trades(F, d, ('BB20x3.0', 'ny17', 'any', 'any', 'any', False, 30), 60, len(d['t'])):
        mi = int(d['t'][i] // 60 % 60) // 5 * 5; n[mi] += 1; w[mi] += win; sym[s] += 1; symw[s] += win
        wd = int((d['t'][i] - 5 * 3600) // 86400 + 3) % 7; dow[wd] += 1; doww[wd] += win
print('BB20 3.0, 30 min, 17-18 NY, all periods, by minute of the hour:')
print(' ', ' '.join(f':{m:02d} {n[m]}/{w[m]/max(n[m],1):.0%}' for m in range(0, 60, 5)))
print('  by instrument:', ' '.join(f'{s[3:]} {symw[s]}/{sym[s]} {symw[s]/sym[s]:.0%}' for s in L.SYMS if sym[s]))
print('  by NY weekday (0=Mon):', ' '.join(f'{k}:{doww[k]}/{dow[k]} {doww[k]/dow[k]:.0%}' for k in sorted(dow)))

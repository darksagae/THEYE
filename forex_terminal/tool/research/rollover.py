"""The 5 pm New York rollover hour, period by period (found by looking at
hours AFTER the hold-out was used, so it is a hypothesis for the forward test)."""
import numpy as np, lab as L, search as S, finalcheck as FC
EDT = (1772953200, 1793512800)   # 2026-03-08 07:00 UTC .. 2026-11-01 06:00 UTC
def ny_hours(t):
    off = np.where((t >= EDT[0]) & (t < EDT[1]), 4, 5) * 3600
    return ((t - off) // 3600) % 24
assert ny_hours(np.array([1790629200]))[0] == 17 and ny_hours(np.array([1768510800]))[0] == 16   # 28 Sep 21:00 UTC, 15 Jan 21:00 UTC
if __name__ == '__main__':
    for tg in ('BB20x3.5', 'BB20x3.0', 'BB50x3.5'):
      for H in (15, 30):
        out = {}
        for s in L.SYMS:
            d = L.load(s); F = S.features(d); nyh = ny_hours(d['t'])
            F['sess']['ny17'] = nyh == 17; F['sess']['not17'] = (nyh != 17) & (((d['t'] // 3600) % 24) >= 7)
            for se in ('ny17', 'not17'):
                for p in range(3):
                    tr = FC.trades(F, d, (tg, se, 'any', 'any', 'any', False, H), *L.period_bounds(d['t'])[p])
                    a = out.setdefault((se, p), [0, 0]); a[0] += sum(x[1] for x in tr); a[1] += len(tr)
        for se, lab in (('ny17', '17-18 New York'), ('not17', 'other hours 07+ UTC')):
            print(f'{tg} H={H:2d} {lab:20s} ' + ' | '.join(f'{["disc","val","HOLD"][p]} {w}/{n} {w/max(n,1):.1%}' for p in range(3) for w, n in [out[(se, p)]]))

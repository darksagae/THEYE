"""Download Deriv's own 1-minute candles (the feed Rise/Fall settles on).
Resumable: each symbol is saved as data/<sym>.npz and extended on rerun."""
import asyncio, os, sys, time, numpy as np
sys.path.insert(0, '../forward_test')
from dws import D
SYMS = sys.argv[1].split(',') if len(sys.argv) > 1 else ['frxEURUSD', 'frxGBPUSD', 'frxUSDJPY', 'frxAUDUSD', 'frxXAUUSD']
START = int(time.mktime(time.strptime('2026-01-05', '%Y-%m-%d')))
END = int(time.time()) - 3600
STEP = 5000 * 60
async def one(d, sym):
    path = f'data/{sym}.npz'
    rows = {}
    if os.path.exists(path):
        z = np.load(path)
        for i in range(len(z['t'])): rows[int(z['t'][i])] = (z['o'][i], z['h'][i], z['l'][i], z['c'][i])
    t = max(rows) + 60 if rows else START
    while t < END:
        for attempt in range(5):
            try:
                r = await d.ask({'ticks_history': sym, 'style': 'candles', 'granularity': 60,
                                 'start': t, 'end': min(t + STEP, END), 'count': 5000}, timeout=60)
                break
            except Exception as e:
                print(sym, 'retry', e, flush=True); await asyncio.sleep(2 + attempt * 2)
                d = await D().open()
        for c in r.get('candles', []):
            rows[int(c['epoch'])] = (float(c['open']), float(c['high']), float(c['low']), float(c['close']))
        t += STEP
    ts = np.array(sorted(rows)); arr = np.array([rows[k] for k in ts])
    os.makedirs('data', exist_ok=True)
    np.savez_compressed(path, t=ts, o=arr[:, 0], h=arr[:, 1], l=arr[:, 2], c=arr[:, 3])
    print(sym, len(ts), time.strftime('%Y-%m-%d %H:%M', time.gmtime(ts[0])), '..',
          time.strftime('%Y-%m-%d %H:%M', time.gmtime(ts[-1])), flush=True)
    return d
async def main():
    d = await D().open()
    for s in SYMS: d = await one(d, s)
asyncio.run(main())

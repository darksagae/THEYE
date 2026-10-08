"""Download Deriv tick history for one symbol, one UTC day per file.

    python3 fetch_ticks.py SYMBOL DAYS

Writes data/SYMBOL/YYYY-MM-DD.npz (times, prices) for each of the last DAYS
complete UTC days. Days already on disk are skipped, so a run that is cut off
continues where it stopped. A window that comes back with Deriv's 5,000-tick
cap is split, so no tick is lost.
"""
import asyncio, os, sys, time
import numpy as np

sys.path.insert(0, os.path.join(os.path.dirname(__file__), '..', 'forward_test'))
import dws  # noqa: E402

SYMBOL = sys.argv[1] if len(sys.argv) > 1 else '1HZ25V'
DAYS = int(sys.argv[2]) if len(sys.argv) > 2 else 30
WINDOW = 3000          # seconds per request; a 1s index fills ~3,000 of the 5,000 cap
PARALLEL = 6
OUT = os.path.join(os.path.dirname(__file__), 'data', SYMBOL)


async def fetch(d, lo, hi):
    delay = 5
    while True:
        r = await d.ask({'ticks_history': SYMBOL, 'start': lo + 1, 'end': hi,
                         'count': 5000, 'style': 'ticks'}, timeout=60)
        err = r.get('error')
        if not err:
            break
        if err.get('code') == 'RateLimit':
            await asyncio.sleep(delay); delay = min(delay * 2, 60); continue
        raise RuntimeError(err)
    h = r.get('history') or {}
    t, p = h.get('times', []), h.get('prices', [])
    if len(t) >= 5000 and hi - lo > 10:
        mid = (lo + hi) // 2
        a = await fetch(d, lo, mid); b = await fetch(d, mid, hi)
        return a[0] + b[0], a[1] + b[1]
    return list(t), list(p)


async def day(d, start):
    spans = [(a, min(a + WINDOW, start + 86400)) for a in range(start - 1, start + 86400 - 1, WINDOW)]
    times, prices = [], []
    for i in range(0, len(spans), PARALLEL):
        got = await asyncio.gather(*[fetch(d, lo, hi) for lo, hi in spans[i:i + PARALLEL]])
        for t, p in got:
            times += t; prices += p
    t = np.array(times, np.int64); p = np.array(prices, float)
    o = np.argsort(t, kind='stable'); t, p = t[o], p[o]
    keep = np.r_[True, t[1:] != t[:-1]]          # windows share an edge second
    return t[keep], p[keep]


async def main():
    os.makedirs(OUT, exist_ok=True)
    today = int(time.time()) // 86400 * 86400
    d = await dws.D().open()
    try:
        for k in range(DAYS, 0, -1):
            start = today - k * 86400
            name = time.strftime('%Y-%m-%d', time.gmtime(start))
            path = os.path.join(OUT, name + '.npz')
            if os.path.exists(path):
                continue
            t0 = time.time()
            t, p = await day(d, start)
            np.savez_compressed(path, times=t, prices=p)
            gaps = int((np.diff(t) > 1).sum())
            print(f'{name}: {len(t)} ticks, {gaps} gaps, {time.time() - t0:.0f}s', flush=True)
    finally:
        await d.ws.close()


if __name__ == '__main__':
    asyncio.run(main())

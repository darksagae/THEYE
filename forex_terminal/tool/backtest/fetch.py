"""Download Dukascopy 1-minute BID candles, one file per day, cached."""
import datetime as dt, os, sys, time, urllib.request, concurrent.futures as cf

UA = 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/126 Safari/537.36'
SYMS = sys.argv[1].split(',')
START = dt.date.fromisoformat(sys.argv[2]); END = dt.date.fromisoformat(sys.argv[3])

def get(sym, d):
    path = f'raw/{sym}/{d.isoformat()}.bi5'
    if os.path.exists(path): return 'cached'
    os.makedirs(f'raw/{sym}', exist_ok=True)
    # Dukascopy months are zero-based.
    url = f'https://datafeed.dukascopy.com/datafeed/{sym}/{d.year}/{d.month-1:02d}/{d.day:02d}/BID_candles_min_1.bi5'
    for attempt in range(12):
        try:
            req = urllib.request.Request(url, headers={'User-Agent': UA})
            with urllib.request.urlopen(req, timeout=40) as r:
                data = r.read()
            open(path + '.tmp', 'wb').write(data); os.replace(path + '.tmp', path)
            return 'ok'
        except urllib.error.HTTPError as e:
            if e.code == 404:
                open(path, 'wb').close(); return 'empty'
            time.sleep(3 + attempt * 2)
        except Exception:
            time.sleep(3 + attempt * 2)
    return 'failed'

jobs = []
d = START
while d <= END:
    if d.weekday() < 5:  # weekdays; weekends hold little or nothing
        for s in SYMS: jobs.append((s, d))
    d += dt.timedelta(days=1)
import random
random.Random(7).shuffle(jobs)
done = 0; stats = {}
with cf.ThreadPoolExecutor(4) as ex:
    for res in ex.map(lambda j: get(*j), jobs):
        stats[res] = stats.get(res, 0) + 1; done += 1
        if done % 25 == 0: print(done, len(jobs), stats, flush=True)
print('DONE', stats, flush=True)

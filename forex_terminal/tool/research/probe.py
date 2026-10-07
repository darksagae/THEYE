import asyncio, sys, time
sys.path.insert(0, '../forward_test')
from dws import D
async def main():
    d = await D().open()
    for start in ('2025-01-02', '2026-01-05', '2026-06-01'):
        t0 = int(time.mktime(time.strptime(start, '%Y-%m-%d'))) + 12*3600
        r = await d.ask({'ticks_history': 'frxEURUSD', 'style': 'candles', 'granularity': 60,
                         'start': t0, 'end': t0 + 5000*60, 'count': 5000})
        c = r.get('candles', [])
        print(start, len(c), r.get('error'), c[:1], c[-1:] if c else '')
asyncio.run(main())

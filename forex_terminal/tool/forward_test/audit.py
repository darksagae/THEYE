"""Check settled paper contracts against Deriv's own tick history.

    python3 audit.py OUTDIR LAST_N
"""
import asyncio, csv, sys
from dws import D
OUT = sys.argv[1]
async def main():
    d = await D().open(); bad = ok = 0
    rows = list(csv.DictReader(open(f'{OUT}/trades.csv')))[-int(sys.argv[2]):]
    for r in rows:
        e, x = int(r['entry_epoch']), int(r['expiry_epoch'])
        h = (await d.ask({'ticks_history': r['symbol'], 'start': e - 10, 'end': x + 10, 'count': 5000}))['history']
        ticks = list(zip(map(int, h['times']), map(float, h['prices'])))
        entry = [p for t, p in ticks if t == e]
        exitp = [(t, p) for t, p in ticks if t <= x][-1]
        side = 1 if r['side'] == 'RISE' else -1
        res = 'win' if side * (exitp[1] - entry[0]) > 0 else 'loss'
        good = entry and abs(entry[0] - float(r['entry'])) < 1e-9 and exitp[0] == int(r['exit_epoch']) and abs(exitp[1] - float(r['exit'])) < 1e-9 and res == r['result']
        ok += bool(good); bad += not good
        if not good: print('MISMATCH', r, entry, exitp, res)
    print(f'audited {ok + bad}: {ok} match Deriv exactly, {bad} do not')
asyncio.run(main())

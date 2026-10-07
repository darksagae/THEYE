"""Score the forward test.  python3 report.py OUTDIR"""
import csv, math, sys, time
from collections import defaultdict

OUT = sys.argv[1] if len(sys.argv) > 1 else 'forward'
BE = 1 / 1.90
SESSIONS = (('Asia 00-07', 0, 7), ('Europe 07-12', 7, 12), ('US 12-17', 12, 17), ('Late 17-24', 17, 24))
# What March-August history said, for comparison.
EXPECTED = {('RSI14 20/80', 15): 56.1, ('RSI14 20/80', 5): 54.7,
            # round 3: the 1 Sep - 7 Oct hold-out
            ('BB20 3.0 NY 17-18h', 15): 65.5, ('BB20 3.0 NY 17-18h', 30): 71.7}

rows = list(csv.DictReader(open(f'{OUT}/trades.csv')))


def market(r):
    return 'forex' if r['symbol'].startswith('frx') else 'synthetic'


def line(label, rs, width=44):
    n = len(rs)
    if n == 0:
        return f'{label:{width}} {0:6d}'
    w = sum(r['result'] == 'win' for r in rs); p = w / n
    lo = p - 1.96 * math.sqrt(p * (1 - p) / n) if 0 < p < 1 else p
    hi = p + 1.96 * math.sqrt(p * (1 - p) / n) if 0 < p < 1 else p
    z = (p - BE) / math.sqrt(BE * (1 - BE) / n)
    nets = ' '.join(f'{(p * (pay - 1) - (1 - p)) * 100:+6.1f}' for pay in (1.95, 1.90, 1.85))
    return f'{label:{width}} {n:6d} {p*100:6.1f}  [{lo*100:4.1f}-{hi*100:5.1f}] {z:+5.1f}  {nets}'


head = f"{'':44} {'trades':>6} {'win%':>6}  {'95% range':>11} {'z>BE':>5}  {'$ per 100 at 1.95 1.90 1.85':>27}"
if rows:
    first = min(int(r['entry_epoch']) for r in rows); last = max(int(r['exit_epoch']) for r in rows)
    print(f"Forward test on Deriv's live feed: {len(rows)} settled paper contracts, "
          f"{time.strftime('%Y-%m-%d %H:%M', time.gmtime(first))} .. {time.strftime('%Y-%m-%d %H:%M', time.gmtime(last))} UTC")
print('Break-even at 1.90x is 52.6%. z>BE above +2 means "better than break-even, beyond luck".\n')

groups = defaultdict(list)
for r in rows:
    groups[(market(r), int(r['minutes']), r['strategy'])].append(r)

sections = sorted({k[:2] for k in groups}, key=lambda k: (k[0] != 'forex', k[1] != 15, -k[1])) or [('forex', 15), ('forex', 5), ('synthetic', 5)]
for mk, mins in sections:
    print(f'== {mk}, {mins}-minute contracts ==')
    print(head)
    keys = sorted({k[2] for k in groups if k[:2] == (mk, mins)},
                  key=lambda s: -sum(r['result'] == 'win' for r in groups[(mk, mins, s)]) / max(len(groups[(mk, mins, s)]), 1))
    for s in keys:
        exp = EXPECTED.get((s, mins)) if mk == 'forex' else None
        print(line(s + (f'  (history {exp}%)' if exp else ''), groups[(mk, mins, s)]))
    print()

CHAMP = 'RSI14 20/80' if any(r['strategy'] == 'RSI14 20/80' for r in rows) else 'BB20 3.0 NY 17-18h'
champ = [r for r in rows if r['strategy'] == CHAMP and market(r) == 'forex']
if champ:
    print(f'== {CHAMP} on forex: by instrument ==')
    print(head)
    for sym in sorted({r['symbol'] for r in champ}):
        print(line(f'{sym}', [r for r in champ if r['symbol'] == sym]))
    print(f'\n== {CHAMP} on forex: by session (entry time, UTC) ==')
    print(head)
    for name, a, b in SESSIONS:
        print(line(name, [r for r in champ if a <= time.gmtime(int(r['entry_epoch'])).tm_hour < b]))
    print('\n== every reversal strategy on forex: by session ==')
    print(head)
    rev = [r for r in rows if market(r) == 'forex' and 'control' not in r['strategy']]
    for name, a, b in SESSIONS:
        print(line(name, [r for r in rev if a <= time.gmtime(int(r['entry_epoch'])).tm_hour < b]))

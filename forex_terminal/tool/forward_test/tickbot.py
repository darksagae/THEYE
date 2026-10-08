"""The uploaded Deriv Bot (wil-bot.xml), run on paper on Deriv's live ticks.

The history test (../research/wilbot.py) replayed the 30 days that ended at
00:00 UTC on 8 October. This carries on from the first tick after that, so
none of these contracts was seen by the history test.

The rules are the bot's own, exactly as wilbot.py replays them:

  * Volatility 25 (1s) Index, Rise, 5 ticks, back to back
  * entry is the first tick after the purchase, exit the 5th tick after the
    entry; Rise wins only if the exit is above the entry (a tie loses)
  * the next purchase is on the tick after the exit
  * stake 0.35, back to 0.35 after a win; after a loss the stake plus 1.5x
    the loss; a single loss of 1,000 or more puts it back to 0.35
  * a session stops at +1,000, and the next one starts at once

and the account is modelled as the bot would meet it: 10,000 to start; a
stake it cannot pay restarts the bot from 0.35 (the file has "restart on
error" on); once even 0.35 cannot be paid the account is lost, and a fresh
10,000 account takes over so the test can go on counting.

The payout is an assumption -- Deriv will not price from this server --
1.95x, as in the history test. Nothing is bought: these are paper contracts
on Deriv's real prices.

    python3 tickbot.py            # catch up to now ("more to do": run again)
    python3 tickbot.py --report   # only rewrite report.txt

Like catchup.py, it is resumable: wilbot/state.json is where it got to, and
trades.csv and sessions.csv are only ever appended. trades.csv (about 12,000
contracts a day) stays out of git: every contract can be rebuilt from Deriv's
tick history, and state.json carries every count the report is made of.
days.csv, one line per UTC day, is the record that is committed.
"""
import asyncio, csv, json, math, os, sys, time

import dws

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, 'wilbot')
SYMBOL = '1HZ25V'
TICKS = 5
BASE = 0.35            # Aposta Inicial / Aposta ao Vencer
MULT_ADD = 1.5         # after a loss: stake + 1.5 x the loss
LOSS_LIMIT = 1000.0    # Limite de Perda
TARGET = 1000.0        # Expectativa de Lucro
PAY = 1.95             # assumed; see above
ACCOUNT = 10000.0
STARTED = 1791417600   # 2026-10-08 00:00:00 UTC: where the history test ended
WINDOW = 3000          # seconds per request: a 1-second index fills ~3,000
BUDGET = 480           # seconds of fetching per run, inside a 590 s timeout

TRADE_FIELDS = ['entry_time', 'exit_time', 'entry', 'exit', 'stake', 'result',
                'profit', 'session', 'session_total', 'account', 'balance']
SESSION_FIELDS = ['session', 'account', 'start', 'end', 'ended', 'contracts',
                  'net', 'longest_losing_run', 'ten_loss_runs', 'restarts']


def r2(v):
    # Half up, to the cent, with the nudge that stops 0.875 rounding to 0.87.
    return math.floor(v * 100 + 0.5 + 1e-7) / 100


def utc(t):
    return time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime(t))


def fresh_state():
    return {
        'symbol': SYMBOL, 'payout': PAY, 'started': STARTED,
        'fetched_to': STARTED, 'last_tick': STARTED,
        'phase': {'skip': 1},          # the first tick is the one it buys on
        'bot': new_session(1, 1, None),
        'account': {'number': 1, 'balance': ACCOUNT},
        'counts': {'contracts': 0, 'wins': 0, 'ties': 0, 'per_stake': 0.0,
                   'net': 0.0, 'peak': 0.0, 'deepest': 0.0, 'busts': 0,
                   'longest': 0, 'restarts': 0, 'sessions_done': 0,
                   'targets': 0, 'ruined': 0, 'ticks': 0},
        'days': {},
    }


def new_session(number, account, start):
    return {'session': number, 'account': account, 'start': start,
            'stake': BASE, 'total': 0.0, 'streak': 0, 'longest': 0,
            'contracts': 0, 'busts': 0, 'restarts': 0}


class Bot:
    def __init__(self, st):
        self.st = st
        self.trades = []
        self.sessions = []

    def end_session(self, how, t):
        st, b = self.st, self.st['bot']
        c = st['counts']
        self.sessions.append({
            'session': b['session'], 'account': b['account'],
            'start': utc(b['start']) if b['start'] else '', 'end': utc(t),
            'ended': how, 'contracts': b['contracts'], 'net': f"{b['total']:.2f}",
            'longest_losing_run': b['longest'], 'ten_loss_runs': b['busts'],
            'restarts': b['restarts']})
        c['sessions_done'] += 1
        day = self.day(t)
        if how == 'target':
            c['targets'] += 1
            day['targets'] += 1
        if how == 'ruined':
            c['ruined'] += 1
            day['ruined'] += 1
            st['account'] = {'number': st['account']['number'] + 1,
                             'balance': ACCOUNT}
        st['bot'] = new_session(b['session'] + 1, st['account']['number'], None)

    def day(self, t):
        return self.st.setdefault('days', {}).setdefault(
            time.strftime('%Y-%m-%d', time.gmtime(t)),
            {'contracts': 0, 'wins': 0, 'net': 0.0, 'busts': 0, 'targets': 0,
             'ruined': 0})

    def tick(self, t, p):
        st = self.st
        st['counts']['ticks'] += 1
        ph = st['phase']
        if 'skip' in ph:
            if ph['skip'] > 0:
                ph['skip'] -= 1          # the tick the bot buys on
                return
            self.enter(t, p)
            return
        ph['after'] += 1
        if ph['after'] >= TICKS:
            self.settle(t, p)
            st['phase'] = {'skip': 1}

    def enter(self, t, p):
        st, b, a = self.st, self.st['bot'], self.st['account']
        if b['start'] is None:
            b['start'] = t
        if b['stake'] > a['balance'] + 1e-9:
            if a['balance'] >= BASE - 1e-9:
                # InsufficientBalance; the file restarts the bot on an error.
                b['stake'] = BASE
                b['streak'] = 0
                b['restarts'] += 1
                st['counts']['restarts'] += 1
            else:
                self.end_session('ruined', t)
                st['bot']['start'] = t
        st['phase'] = {'entry_time': t, 'entry': p, 'after': 0,
                       'stake': st['bot']['stake']}

    def settle(self, t, p):
        st, ph = self.st, self.st['phase']
        b, a, c = st['bot'], st['account'], st['counts']
        stake, entry = ph['stake'], ph['entry']
        won = p > entry
        if won:
            profit = r2(r2(stake * PAY) - stake)
            b['stake'] = BASE
            b['streak'] = 0
            c['wins'] += 1
        else:
            if p == entry:
                c['ties'] += 1
            profit = -stake
            b['streak'] += 1
            b['longest'] = max(b['longest'], b['streak'])
            c['longest'] = max(c['longest'], b['streak'])
            b['stake'] = r2(stake + MULT_ADD * stake)
            if -profit >= LOSS_LIMIT:
                b['stake'] = BASE
                b['streak'] = 0
                b['busts'] += 1
                c['busts'] += 1
                self.day(t)['busts'] += 1
        b['total'] = r2(b['total'] + profit)
        b['contracts'] += 1
        a['balance'] = r2(a['balance'] + profit)
        c['contracts'] += 1
        day = self.day(t)
        day['contracts'] += 1
        day['wins'] += 1 if won else 0
        day['net'] = r2(day['net'] + profit)
        c['per_stake'] += profit / stake
        c['net'] = r2(c['net'] + profit)
        c['peak'] = max(c['peak'], c['net'])
        c['deepest'] = min(c['deepest'], r2(c['net'] - c['peak']))
        self.trades.append({
            'entry_time': utc(ph['entry_time']), 'exit_time': utc(t),
            'entry': entry, 'exit': p, 'stake': f'{stake:.2f}',
            'result': 'won' if won else 'lost', 'profit': f'{profit:.2f}',
            'session': b['session'], 'session_total': f"{b['total']:.2f}",
            'account': a['number'], 'balance': f"{a['balance']:.2f}"})
        if b['total'] >= TARGET:
            self.end_session('target', t)


async def fetch(d, lo, hi):
    """Every tick in (lo, hi], splitting a window that hits Deriv's cap."""
    delay = 5
    while True:
        r = await d.ask({'ticks_history': SYMBOL, 'start': lo + 1, 'end': hi,
                         'count': 5000, 'style': 'ticks'}, timeout=60)
        err = r.get('error')
        if not err:
            break
        if err.get('code') == 'RateLimit':
            await asyncio.sleep(delay)
            delay = min(delay * 2, 60)
            continue
        raise RuntimeError(err)
    h = r.get('history') or {}
    t, p = list(h.get('times', [])), list(h.get('prices', []))
    if len(t) >= 5000 and hi - lo > 10:
        mid = (lo + hi) // 2
        a = await fetch(d, lo, mid)
        b = await fetch(d, mid, hi)
        return a[0] + b[0], a[1] + b[1]
    return t, p


def path(name):
    return os.path.join(OUT, name)


def rows(name):
    if not os.path.exists(path(name)):
        return 0
    with open(path(name)) as f:
        return max(sum(1 for _ in f) - 1, 0)


def keep_rows(name, n):
    """Cut a file back to its header and n rows: what the state says."""
    with open(path(name)) as f:
        lines = f.readlines()
    with open(path(name), 'w') as f:
        f.writelines(lines[:n + 1])


def append(name, fields, items):
    new = not os.path.exists(path(name))
    with open(path(name), 'a', newline='') as f:
        w = csv.DictWriter(f, fieldnames=fields)
        if new:
            w.writeheader()
        w.writerows(items)


def load():
    os.makedirs(OUT, exist_ok=True)
    if not os.path.exists(path('state.json')):
        return fresh_state()
    with open(path('state.json')) as f:
        st = json.load(f)
    # A run cut off between appending and saving the state would otherwise
    # count those contracts twice.
    c = st['counts']
    if rows('trades.csv') > c['contracts']:
        keep_rows('trades.csv', c['contracts'])
    if rows('sessions.csv') > c['sessions_done']:
        keep_rows('sessions.csv', c['sessions_done'])
    return st


def save(st, bot):
    append('trades.csv', TRADE_FIELDS, bot.trades)
    append('sessions.csv', SESSION_FIELDS, bot.sessions)
    bot.trades, bot.sessions = [], []
    with open(path('days.csv'), 'w', newline='') as f:
        w = csv.writer(f)
        w.writerow(['day', 'contracts', 'won', 'win_rate', 'net', 'ten_loss_runs',
                    'sessions_to_target', 'accounts_lost'])
        for day, v in sorted(st.get('days', {}).items()):
            n = v['contracts']
            w.writerow([day, n, v['wins'], f"{v['wins'] / n:.4f}" if n else '',
                        f"{v['net']:.2f}", v['busts'], v['targets'], v['ruined']])
    tmp = path('state.json.tmp')
    with open(tmp, 'w') as f:
        json.dump(st, f, indent=1)
    os.replace(tmp, path('state.json'))


def report(st):
    c, b, a = st['counts'], st['bot'], st['account']
    n, w = c['contracts'], c['wins']
    hours = max((st['last_tick'] - st['started']) / 3600, 1e-9)
    be = 1 / PAY
    out = [f"Wil Bot live paper test: every {SYMBOL} tick from {utc(st['started'])} UTC to "
           f"{utc(st['last_tick'])} UTC ({hours:.1f} h),",
           'the first ticks after the 30 days of history. The bot\'s own rules; nothing is bought;',
           f'the payout is assumed at {PAY:.2f}x (Deriv will not price from this server).', '']
    if n == 0:
        out.append('No contracts yet.')
        return '\n'.join(out) + '\n'
    z = (w / n - be) / math.sqrt(be * (1 - be) / n)
    z50 = (w / n - 0.5) / math.sqrt(0.25 / n)
    out += [
        f'Contracts       {n:,} (one every {hours * 3600 / n:.1f} s), {c["ties"]} ties',
        f'Rise won        {w:,} = {w / n:.2%}; needed {be:.2%} at {PAY:.2f}x  '
        f'(z vs break-even {z:+.1f}; vs a coin {z50:+.2f})',
        f'At one stake    {c["per_stake"] / n * 100:+.2f}% of every stake '
        f'(at 1.90x: {(w * 0.90 - (n - w)) / n * 100:+.2f}%)',
        f'Losing runs     longest {c["longest"]}; ten-loss runs (-2,238.09 each): {c["busts"]}'
        f' (one every {hours / c["busts"]:.1f} h)' if c['busts'] else
        f'Losing runs     longest {c["longest"]}; no ten-loss run yet',
        '',
        f'The money, from 10,000 accounts:',
        f'  net over the test     {c["net"]:+,.2f}   (deepest fall {c["deepest"]:,.2f})',
        f'  sessions to +1,000    {c["targets"]}',
        f'  accounts lost         {c["ruined"]}',
        f'  restarts (a stake the account could not pay)  {c["restarts"]}',
        f'  now                   session {b["session"]} at {b["total"]:+,.2f}, next stake '
        f'{b["stake"]:.2f}, account {a["number"]} balance {a["balance"]:,.2f}',
        '',
        'What the 30 days of history said: Rise won 50.05% of 370,288 (z -15.0 against 51.28%);',
        'left running, -56,199 with 182 ten-loss runs (one every 4.0 h); from 10,000, about 1',
        'session in 6 loses the account and the average session loses about 775.',
    ]
    return '\n'.join(out) + '\n'


async def run():
    st = load()
    bot = Bot(st)
    d = await dws.D().open()
    t0 = time.time()
    before = st['counts']['contracts']
    ticks = 0
    try:
        now = int(time.time()) - 5
        while st['fetched_to'] < now and time.time() - t0 < BUDGET:
            lo = st['fetched_to']
            hi = min(lo + WINDOW, now)
            times, prices = await fetch(d, lo, hi)
            for t, p in sorted(zip(times, prices)):
                if t <= st['last_tick']:
                    continue
                bot.tick(t, float(p))
                st['last_tick'] = t
                ticks += 1
            st['fetched_to'] = hi
            save(st, bot)
    finally:
        await d.ws.close()
    done = st['fetched_to'] >= int(time.time()) - 65
    with open(path('report.txt'), 'w') as f:
        f.write(report(st))
    with open(path('heartbeat'), 'w') as f:
        f.write(f"{int(time.time())}\n")
    line = (f"{time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime())} tickbot: {ticks} ticks, "
            f"{st['counts']['contracts'] - before} contracts; complete up to "
            f"{utc(st['last_tick'])} {'(done)' if done else '(more to do)'}")
    with open(path('engine.log'), 'a') as f:
        f.write(line + '\n')
    print(line)


if __name__ == '__main__':
    if '--report' in sys.argv:
        st = load()
        with open(path('report.txt'), 'w') as f:
            f.write(report(st))
        print(report(st))
    else:
        asyncio.run(run())

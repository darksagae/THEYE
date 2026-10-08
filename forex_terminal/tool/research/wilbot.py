"""The uploaded Deriv Bot strategy (wil-bot.xml), replayed on real ticks.

What the bot does, read from its blocks:

  * Volatility 25 (1s) Index (1HZ25V), Rise/Fall, 5 ticks, USD
  * before every purchase: buy CALL (Rise) -- there is no signal
  * stake starts at 0.35 ("Aposta Inicial")
  * after a win: stake back to 0.35 ("Aposta ao Vencer")
  * after a loss: stake += 1.5 x the loss, i.e. 2.5x the stake just lost;
    if that one loss was >= 1000 ("Limite de Perda"), stake back to 0.35
  * trade again while total profit < 1000 ("Expectativa de Lucro"), then stop

Contract model (Deriv's rule for tick contracts): bought as soon as the last
one settles; the entry spot is the first tick after the purchase, the exit
spot is the 5th tick after the entry; Rise wins only if exit > entry. The
next purchase is made on the tick after the exit (the bot hears the result,
then buys). Stakes and payouts are rounded to the cent, as Deriv does.

The payout could not be read from this server (Deriv refuses to price here),
so it is a parameter. 1.95x is used throughout and 1.90x / 1.96x are shown.

    python3 wilbot.py
"""
import glob, math, os, sys, time
import numpy as np

HERE = os.path.dirname(__file__)
SYMBOL = '1HZ25V'
TICKS = 5
BASE = 0.35          # Aposta Inicial / Aposta ao Vencer
MULT_ADD = 1.5       # stake += 1.5 x loss
LOSS_LIMIT = 1000.0  # Limite de Perda: a single loss this big resets the stake
TARGET = 1000.0      # Expectativa de Lucro: stop when total profit reaches it


def load():
    t, p = [], []
    for f in sorted(glob.glob(os.path.join(HERE, 'data', SYMBOL, '*.npz'))):
        z = np.load(f); t.append(z['times']); p.append(z['prices'])
    return np.concatenate(t), np.concatenate(p)


def outcomes(prices):
    """Back-to-back 5-tick Rise contracts: entry index e, exit e+5, next
    entry e+7 (buy on the tick after the exit, enter on the one after)."""
    e = np.arange(1, len(prices) - TICKS, TICKS + 2)
    x = e + TICKS
    move = prices[x] - prices[e]
    return e, move > 0, move == 0


def r2(v):
    # Half up, to the cent. The epsilon stops 0.875 (stored as 0.87499...)
    # rounding down to 0.87 when Deriv would charge 0.88.
    return math.floor(v * 100 + 0.5 + 1e-7) / 100


def run_bot(win, pay, start=0, balance=None, stop_at_target=True, restart=True):
    """One run of the bot from contract `start`.

    Stops at the profit target. With a balance, a stake the account cannot
    pay is what Deriv Bot meets as an InsufficientBalance error: the XML has
    "restart on error" switched on, so the bot starts again from 0.35 and
    carries on with what is left (restart=True), until even 0.35 cannot be
    paid ('ruined'). restart=False stops at the first stake it cannot pay."""
    stake = BASE; total = 0.0; peak = 0.0; worst = 0.0; busts = 0; restarts = 0
    bal = balance; i = start; n = 0; streak = 0; longest = 0
    while i < len(win):
        if bal is not None and stake > bal + 1e-9:
            if restart and bal >= BASE - 1e-9:
                stake = BASE; streak = 0; restarts += 1
            else:
                return dict(end='ruined', trades=n, total=total, worst=worst, busts=busts,
                            restarts=restarts, longest=longest, at=i)
        n += 1
        if win[i]:
            profit = r2(r2(stake * pay) - stake)
            stake = BASE; streak = 0
        else:
            profit = -stake
            streak += 1; longest = max(longest, streak)
            stake = r2(stake + MULT_ADD * stake)
            if -profit >= LOSS_LIMIT:
                stake = BASE; busts += 1; streak = 0
        total = r2(total + profit)
        if bal is not None:
            bal = r2(bal + profit)
        peak = max(peak, total); worst = min(worst, total - peak)
        i += 1
        if stop_at_target and total >= TARGET:
            return dict(end='target', trades=n, total=total, worst=worst, busts=busts,
                        restarts=restarts, longest=longest, at=i)
    return dict(end='data', trades=n, total=total, worst=worst, busts=busts,
                restarts=restarts, longest=longest, at=i)


def streaks(win):
    runs = []; k = 0
    for w in win:
        if w:
            if k: runs.append(k)
            k = 0
        else:
            k += 1
    if k: runs.append(k)
    return np.array(runs)


def main():
    t, p = load()
    days = (t[-1] - t[0]) / 86400
    e, win, tie = outcomes(p)
    n = len(win); w = int(win.sum())
    print(f'{SYMBOL}: {len(t):,} ticks over {days:.1f} days '
          f'({time.strftime("%Y-%m-%d", time.gmtime(t[0]))} .. {time.strftime("%Y-%m-%d", time.gmtime(t[-1]))})')
    print(f'Back-to-back 5-tick Rise contracts: {n:,} '
          f'(one every {days * 86400 / n:.1f} s)\n')

    print('1. Does "always buy Rise" win more often than it must?')
    for pay in (1.90, 1.95, 1.96):
        be = 1 / pay
        z = (w / n - be) / math.sqrt(be * (1 - be) / n)
        print(f'   payout {pay:.2f}x: break-even {be:.2%}, won {w:,}/{n:,} = {w / n:.3%}, '
              f'ties {int(tie.sum())}, z vs break-even {z:+.1f}')
    z50 = (w / n - 0.5) / math.sqrt(0.25 / n)
    print(f'   against a fair coin (50%): z {z50:+.2f}  -> no measurable lean either way')
    for pay in (1.90, 1.95, 1.96):
        flat = w * (pay - 1) - (n - w)
        print(f'   flat $1 every contract at {pay:.2f}x: {flat:+,.0f} over {n:,} contracts '
              f'({flat / n * 100:+.2f}% of every stake)')

    print('\n2. Losing streaks (what the 2.5x stake has to survive)')
    runs = streaks(win)
    q = 1 - w / n
    print('   length   seen   expected for a fair coin')
    for L in range(6, 16):
        seen = int((runs == L).sum()) if L < 15 else int((runs >= 15).sum())
        exp = n * (1 - q) ** 2 * q ** L if L < 15 else n * (1 - q) * q ** 15
        print(f'   {L:>4}{"+" if L == 15 else " "}   {seen:6d}   {exp:8.1f}')
    print(f'   longest: {runs.max()} losses in a row')

    print('\n   The stake ladder (0.35, +1.5x each loss):')
    s = BASE; lost = 0.0; ladder = []
    for k in range(1, 11):
        lost = r2(lost + s); ladder.append((k, s, lost)); s = r2(s + MULT_ADD * s)
    for k, s, lost in ladder:
        print(f'   loss {k:2d}: stake {s:9.2f}   lost so far {lost:9.2f}')
    print(f'   The 10th stake ({ladder[-1][1]:,.2f}) is over the $1,000 limit, so losing it resets the stake:'
          f' a 10-loss run costs {ladder[-1][2]:,.2f}.')

    PAY = 1.95
    hours = days * 24
    print(f'\n3. The bot left running for the whole {days:.0f} days at {PAY}x, no balance limit')
    r = run_bot(win, PAY, stop_at_target=False)
    print(f'   net {r["total"]:+,.2f} after {r["trades"]:,} contracts; {r["busts"]} ten-loss runs '
          f'(one every {hours / max(r["busts"], 1):.1f} h); deepest fall {r["worst"]:,.2f}')
    for pay in (1.90, 1.96):
        rr = run_bot(win, pay, stop_at_target=False)
        print(f'   at {pay}x instead: net {rr["total"]:+,.2f}')
    per = r['total'] / days
    print(f'   that is {per:+,.0f} a day: each ten-loss run costs {ladder[-1][2]:,.0f}, and the '
          f'~{(r["trades"] / max(r["busts"], 1)) / 2:,.0f} winning cycles between two of them win back less than that')

    print('\n4. Sessions as the XML runs them: start at 0.35, stop at +$1,000, restart from 0.35 when')
    print('   a stake cannot be paid, finished when even 0.35 cannot.  Real ticks, a new start every')
    print('   2,000 contracts (sessions overlap, so read these as a check on section 5, not alone):')
    for bal in (100, 500, 1000, 2500, 10000):
        ends = {'target': 0, 'ruined': 0, 'data': 0}; got = []; hrs = []
        for s0 in range(0, n - 60000, 2000):
            rr = run_bot(win, PAY, start=s0, balance=bal)
            ends[rr['end']] += 1; got.append(rr['total'])
            if rr['end'] == 'target':
                hrs.append(rr['trades'] * hours / n)
        k = sum(ends.values())
        print(f'   ${bal:>6,}: reached +$1,000 in {ends["target"] / k:5.1%} (median {np.median(hrs) if hrs else 0:.1f} h), '
              f'lost the account in {ends["ruined"] / k:5.1%}; average result {np.mean(got):+,.0f}')

    print('\n5. The same, 20,000 independent sessions each (fair coin at the measured win rate)')
    rng = np.random.default_rng(7)
    pw = w / n
    for bal in (500, 1000, 2500, 10000):
        ends = {'target': 0, 'ruined': 0, 'data': 0}; res = []; lost = []; clean = 0
        for _ in range(20000):
            sim = rng.random(200000) < pw
            rr = run_bot(sim, PAY, balance=bal)
            ends[rr['end']] += 1; res.append(rr['total'])
            if rr['end'] == 'ruined':
                lost.append(rr['total'])
            if rr['end'] == 'target' and rr['busts'] == 0 and rr['restarts'] == 0:
                clean += 1
        print(f'   ${bal:>6,}: +$1,000 reached {ends["target"] / 20000:5.1%} '
              f'({clean / 20000:.1%} with no ten-loss run at all), '
              f'account lost {ends["ruined"] / 20000:5.1%}; '
              f'average result {np.mean(res):+,.0f} per session')


if __name__ == '__main__':
    main()

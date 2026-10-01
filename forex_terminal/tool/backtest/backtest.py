"""Backtest common Rise/Fall strategies on real 1-minute bars.

Contract model (Deriv Rise/Fall, stake basis):
  * decide at the close of minute t, entry = close[t]
  * exit = close[t + H] (H minutes later)
  * Rise wins only if exit > entry; Fall only if exit < entry; equal loses
  * a win returns PAYOUT x stake, a loss returns nothing
  * one contract at a time: no new trade until the last one has expired

Honesty rules:
  * every strategy is fixed in advance -- no parameter was tuned on this data
  * data is split in time: first two thirds "in-sample", last third
    "out-of-sample". A strategy that only works in one half is luck.
"""
import glob, json, lzma, math, os, random, struct, sys
import numpy as np

SYMS = ['EURUSD', 'GBPUSD', 'USDJPY', 'AUDUSD', 'XAUUSD']
PAYOUTS = [1.95, 1.90, 1.85]


def load(sym):
    ts, o, c, h, l, v = [], [], [], [], [], []
    for f in sorted(glob.glob(f'raw/{sym}/*.bi5')):
        if os.path.basename(f) < '2026-03':
            continue  # stray files from the first, abandoned download
        raw = open(f, 'rb').read()
        if not raw:
            continue
        try:
            b = lzma.decompress(raw)
        except lzma.LZMAError:
            continue
        day = os.path.basename(f)[:10]
        base = int(np.datetime64(day + 'T00:00:00', 's').astype(np.int64))
        n = len(b) // 24
        arr = np.frombuffer(b[: n * 24], dtype=np.dtype([
            ('t', '>i4'), ('o', '>i4'), ('c', '>i4'), ('l', '>i4'),
            ('h', '>i4'), ('v', '>f4')]))
        ts.append(base + arr['t'].astype(np.int64))
        o.append(arr['o']); c.append(arr['c']); l.append(arr['l'])
        h.append(arr['h']); v.append(arr['v'])
    if not ts:
        return None
    d = dict(t=np.concatenate(ts), o=np.concatenate(o).astype(float),
             c=np.concatenate(c).astype(float), l=np.concatenate(l).astype(float),
             h=np.concatenate(h).astype(float), v=np.concatenate(v).astype(float))
    order = np.argsort(d['t'])
    return {k: a[order] for k, a in d.items()}


# ------------------------------------------------------------ indicators

def ema(x, n):
    out = np.empty_like(x); a = 2 / (n + 1); out[0] = x[0]
    for i in range(1, len(x)):
        out[i] = a * x[i] + (1 - a) * out[i - 1]
    return out


def sma(x, n):
    cs = np.cumsum(np.insert(x, 0, 0.0))
    out = np.full_like(x, np.nan); out[n - 1:] = (cs[n:] - cs[:-n]) / n
    return out


def rolling_std(x, n):
    m = sma(x, n); m2 = sma(x * x, n)
    return np.sqrt(np.maximum(m2 - m * m, 0))


def rsi(c, n=14):
    d = np.diff(c, prepend=c[0])
    up = np.where(d > 0, d, 0.0); dn = np.where(d < 0, -d, 0.0)
    au = np.empty_like(c); ad = np.empty_like(c); au[0] = ad[0] = 0
    for i in range(1, len(c)):  # Wilder smoothing
        au[i] = (au[i - 1] * (n - 1) + up[i]) / n
        ad[i] = (ad[i - 1] * (n - 1) + dn[i]) / n
    rs = au / np.where(ad == 0, np.nan, ad)
    return np.where(ad == 0, 100.0, 100 - 100 / (1 + rs))


def rolling_max(x, n):
    from numpy.lib.stride_tricks import sliding_window_view as sw
    out = np.full_like(x, np.nan); out[n - 1:] = sw(x, n).max(axis=1); return out


def rolling_min(x, n):
    from numpy.lib.stride_tricks import sliding_window_view as sw
    out = np.full_like(x, np.nan); out[n - 1:] = sw(x, n).min(axis=1); return out


def shift(x, k):
    out = np.full_like(x, np.nan, dtype=float); out[k:] = x[:-k]; return out


# ------------------------------------------------------------ strategies
# Each returns an array: +1 = buy Rise, -1 = buy Fall, 0 = no trade.

def strategies(d, seed):
    c, o, h, l = d['c'], d['o'], d['h'], d['l']
    n = len(c)
    S = {}
    rng = np.random.default_rng(seed)
    S['Random coin flip (baseline)'] = rng.choice([-1, 1], n)
    S['Always Rise'] = np.ones(n)
    S['Follow last candle'] = np.sign(c - o)
    S['Follow last 5 min'] = np.sign(c - shift(c, 5))
    S['Fade last 5 min'] = -np.sign(c - shift(c, 5))
    e9, e21, e50 = ema(c, 9), ema(c, 21), ema(c, 50)
    cross = np.sign(e9 - e21); prev = shift(cross, 1)
    S['EMA 9/21 crossover'] = np.where((cross != prev) & ~np.isnan(prev), cross, 0)
    S['Trend: price vs EMA 50'] = np.sign(c - e50)
    r = rsi(c)
    S['RSI 14 reversal (30/70)'] = np.where(r < 30, 1, np.where(r > 70, -1, 0))
    S['RSI 14 momentum (70/30)'] = np.where(r > 70, 1, np.where(r < 30, -1, 0))
    m20, sd20 = sma(c, 20), rolling_std(c, 20)
    S['Bollinger 20,2 reversal'] = np.where(c < m20 - 2 * sd20, 1, np.where(c > m20 + 2 * sd20, -1, 0))
    S['Bollinger 20,2 breakout'] = np.where(c > m20 + 2 * sd20, 1, np.where(c < m20 - 2 * sd20, -1, 0))
    hh, ll = rolling_max(h, 14), rolling_min(l, 14)
    k = 100 * (c - ll) / np.where(hh - ll == 0, np.nan, hh - ll)
    ks = sma(np.nan_to_num(k, nan=50), 3)
    S['Stochastic 14,3 reversal (20/80)'] = np.where(ks < 20, 1, np.where(ks > 80, -1, 0))
    macd = ema(c, 12) - ema(c, 26); sig = ema(macd, 9)
    mc = np.sign(macd - sig); mp = shift(mc, 1)
    S['MACD 12,26,9 signal cross'] = np.where((mc != mp) & ~np.isnan(mp), mc, 0)
    ph, pl = shift(rolling_max(h, 15), 1), shift(rolling_min(l, 15), 1)
    S['15-min breakout'] = np.where(c > ph, 1, np.where(c < pl, -1, 0))
    body = c - o; pbody = shift(body, 1)
    bull_engulf = (pbody < 0) & (body > 0) & (c > shift(o, 1)) & (o < shift(c, 1))
    bear_engulf = (pbody > 0) & (body < 0) & (c < shift(o, 1)) & (o > shift(c, 1))
    S['Engulfing candle'] = np.where(bull_engulf, 1, np.where(bear_engulf, -1, 0))
    col = np.sign(body)
    three_up = (col > 0) & (shift(col, 1) > 0) & (shift(col, 2) > 0)
    three_dn = (col < 0) & (shift(col, 1) < 0) & (shift(col, 2) < 0)
    S['3 same candles, then reverse'] = np.where(three_up, -1, np.where(three_dn, 1, 0))
    S['3 same candles, then follow'] = np.where(three_up, 1, np.where(three_dn, -1, 0))
    # Multi-timeframe: 60-min trend (EMA 60 slope) + 1-min RSI pullback.
    e60 = ema(c, 60); slope = np.sign(e60 - shift(e60, 15))
    S['Trend + RSI pullback'] = np.where((slope > 0) & (r < 40), 1, np.where((slope < 0) & (r > 60), -1, 0))
    return {k: np.nan_to_num(v).astype(int) for k, v in S.items()}


# ------------------------------------------------------------ simulation

def run(d, sig, H, lo, hi):
    """Walk bars lo..hi, one contract at a time. Returns list of (win, t)."""
    c, t, v = d['c'], d['t'], d['v']
    out = []
    i = lo
    while i < hi - H:
        s = sig[i]
        # Only when the market is actually trading at entry and the exit bar
        # is exactly H minutes later (no weekend or gap in between).
        if s != 0 and v[i] > 0 and t[i + H] - t[i] == 60 * H:
            move = c[i + H] - c[i]
            out.append(1 if s * move > 0 else (2 if move == 0 else 0))
            i += H
        else:
            i += 1
    return out


def stats(wins, payout):
    n = len(wins)
    if n == 0:
        return None
    w = sum(wins); p = w / n
    se = math.sqrt(p * (1 - p) / n) if 0 < p < 1 else 0
    be = 1 / payout
    # z against break-even: how many standard errors above the line.
    z = (p - be) / math.sqrt(be * (1 - be) / n)
    net = w * (payout - 1) - (n - w)
    return dict(n=n, win=p, lo=p - 1.96 * se, hi=p + 1.96 * se, z=z, net_per_trade=net / n)


def main():
    H_LIST = [int(x) for x in (sys.argv[1] if len(sys.argv) > 1 else '5').split(',')]
    results = []
    for sym in SYMS:
        d = load(sym)
        if d is None:
            print(sym, 'no data'); continue
        n = len(d['c']); split = int(n * 2 / 3)
        span = (str(np.datetime64(int(d['t'][0]), 's'))[:10], str(np.datetime64(int(d['t'][-1]), 's'))[:10],
                str(np.datetime64(int(d['t'][split]), 's'))[:10])
        print(f'{sym}: {n} bars {span[0]} .. {span[1]} (out-of-sample from {span[2]})', flush=True)
        S = strategies(d, seed=hash(sym) % 2**32)
        for H in H_LIST:
            for name, sig in S.items():
                ins = run(d, sig, H, 60, split)
                oos = run(d, sig, H, split, n)
                results.append(dict(sym=sym, H=H, strategy=name, ins=ins, oos=oos, span=span))
    json.dump([{**r, 'ins': r['ins'], 'oos': r['oos']} for r in results], open(f'results_H{"-".join(map(str,H_LIST))}.json', 'w'))
    return results


if __name__ == '__main__':
    main()

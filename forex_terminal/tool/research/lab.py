"""Shared research code: data, indicators, the Rise/Fall contract model, stats.

Contract model (same as the forward test): decide at the close of minute i,
entry = close[i], exit = close[i+H]. Rise wins only if exit > entry, Fall only
if exit < entry; an unchanged price loses. One contract per instrument at a
time (the next trade can only start after the previous one has expired).

Periods are fixed before any result is seen:
  DISCOVERY  2026-01-05 .. 2026-06-30   choose rules here only
  VALIDATION 2026-07-01 .. 2026-08-31   keep only what still works here
  HOLDOUT    2026-09-01 .. now          looked at once, for the finalists
"""
import math, numpy as np
from numba import njit

SYMS = ['frxEURUSD', 'frxGBPUSD', 'frxUSDJPY', 'frxAUDUSD', 'frxXAUUSD']
T_VAL = 1782864000    # 2026-07-01 00:00 UTC
T_HOLD = 1788220800   # 2026-09-01 00:00 UTC
PAYOUT = 1.90
BE = 1 / PAYOUT


def load(sym):
    z = np.load(f'data/{sym}.npz')
    return {k: z[k].astype(float) if k != 't' else z[k].astype(np.int64) for k in ('t', 'o', 'h', 'l', 'c')}


# ------------------------------------------------------------ indicators

@njit(cache=True)
def ema(x, n):
    out = np.empty_like(x); a = 2.0 / (n + 1); out[0] = x[0]
    for i in range(1, len(x)):
        out[i] = a * x[i] + (1 - a) * out[i - 1]
    return out


@njit(cache=True)
def rsi(c, n):
    out = np.full(len(c), 50.0); au = 0.0; ad = 0.0
    for i in range(1, len(c)):
        d = c[i] - c[i - 1]
        up = d if d > 0 else 0.0; dn = -d if d < 0 else 0.0
        au = (au * (n - 1) + up) / n; ad = (ad * (n - 1) + dn) / n
        out[i] = 100.0 if ad == 0 else 100 - 100 / (1 + au / ad)
    return out


def sma(x, n):
    cs = np.cumsum(np.insert(x, 0, 0.0))
    out = np.full_like(x, np.nan); out[n - 1:] = (cs[n:] - cs[:-n]) / n
    return out


def rstd(x, n):
    m = sma(x, n); m2 = sma(x * x, n)
    return np.sqrt(np.maximum(m2 - m * m, 0))


def rmax(x, n):
    from numpy.lib.stride_tricks import sliding_window_view as sw
    out = np.full_like(x, np.nan); out[n - 1:] = sw(x, n).max(axis=1); return out


def rmin(x, n):
    from numpy.lib.stride_tricks import sliding_window_view as sw
    out = np.full_like(x, np.nan); out[n - 1:] = sw(x, n).min(axis=1); return out


def lag(x, k):
    out = np.full_like(x, np.nan, dtype=float); out[k:] = x[:-k]; return out


@njit(cache=True)
def adx(h, l, c, n):
    m = len(c); out = np.full(m, 20.0)
    tr_s = 0.0; pd_s = 0.0; md_s = 0.0; ax = 20.0
    for i in range(1, m):
        tr = max(h[i] - l[i], abs(h[i] - c[i - 1]), abs(l[i] - c[i - 1]))
        up = h[i] - h[i - 1]; dn = l[i - 1] - l[i]
        pdm = up if (up > dn and up > 0) else 0.0
        mdm = dn if (dn > up and dn > 0) else 0.0
        tr_s = tr_s - tr_s / n + tr; pd_s = pd_s - pd_s / n + pdm; md_s = md_s - md_s / n + mdm
        if tr_s > 0:
            pdi = 100 * pd_s / tr_s; mdi = 100 * md_s / tr_s
            dx = 100 * abs(pdi - mdi) / (pdi + mdi) if pdi + mdi > 0 else 0.0
            ax = (ax * (n - 1) + dx) / n
        out[i] = ax
    return out


def resample_close(t, c, minutes):
    """Close of the most recent COMPLETED higher-timeframe bar, at each minute.
    Uses only information available at the close of minute i (no look-ahead)."""
    bucket = (t + 60) // (60 * minutes)          # bar that minute i closes into
    out = np.full_like(c, np.nan)
    last_closed = np.nan; cur = bucket[0]
    for i in range(len(c)):
        if bucket[i] != cur:
            cur = bucket[i]
        # minute i is the last minute of its bucket if the next minute is a new bucket
        if i + 1 == len(c) or bucket[i + 1] != bucket[i]:
            last_closed = c[i]
        out[i] = last_closed
    return out


# ------------------------------------------------------------ contract model

@njit(cache=True)
def run(t, c, sig, H, lo, hi):
    """Greedy one-at-a-time trades over bars lo..hi. Returns (idx, win)."""
    idx = np.empty(hi - lo, np.int64); win = np.empty(hi - lo, np.int8); k = 0
    i = lo
    while i < hi - H:
        s = sig[i]
        if s != 0 and t[i + H] - t[i] == 60 * H:
            mv = c[i + H] - c[i]
            idx[k] = i; win[k] = 1 if s * mv > 0 else 0; k += 1
            i += H
        else:
            i += 1
    return idx[:k], win[:k]


def z_be(w, n, be=BE):
    return (w / n - be) / math.sqrt(be * (1 - be) / n) if n else 0.0


def wilson(w, n, z=1.96):
    if n == 0: return (0, 0)
    p = w / n; d = 1 + z * z / n
    centre = (p + z * z / (2 * n)) / d; half = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return centre - half, centre + half


def period_bounds(t):
    a = int(np.searchsorted(t, T_VAL)); b = int(np.searchsorted(t, T_HOLD))
    return (60, a), (a, b), (b, len(t))

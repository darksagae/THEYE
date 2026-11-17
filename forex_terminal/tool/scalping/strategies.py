"""Closed-bar research hypotheses, NOT evidence of a profitable strategy."""
import math


def valid(closes):
    return len(closes) >= 204 and all(math.isfinite(x) and x > 0 for x in closes)


def ema(values, period):
    if not values or period < 1:
        raise ValueError('nonempty values and positive period required')
    alpha = 2 / (period + 1)
    out = [values[0]]
    for value in values[1:]:
        out.append(out[-1] + alpha * (value - out[-1]))
    return out


def rsi(values, period=14):
    """Wilder RSI; flat prices are neutral, not overbought."""
    if len(values) <= period:
        return None
    changes = [b - a for a, b in zip(values, values[1:])]
    gain = sum(max(x, 0) for x in changes[:period]) / period
    loss = sum(max(-x, 0) for x in changes[:period]) / period
    for change in changes[period:]:
        gain = (gain * (period - 1) + max(change, 0)) / period
        loss = (loss * (period - 1) + max(-change, 0)) / period
    if gain == loss == 0:
        return 50.0
    return 100.0 if loss == 0 else 100 - 100 / (1 + gain / loss)


def trend_cross(closes):
    """5/20 EMA cross, price + 3-bar slope on the same side of EMA200.

    EMA choice, 1m bars and slope window are explicit research adaptations
    of IG's MA illustration, not its independently verified performance.
    """
    if not valid(closes):
        return 0
    fast, slow, trend = (ema(closes, p) for p in (5, 20, 200))
    if fast[-2] <= slow[-2] and fast[-1] > slow[-1] and closes[-1] > trend[-1] > trend[-4]:
        return 1
    if fast[-2] >= slow[-2] and fast[-1] < slow[-1] and closes[-1] < trend[-1] < trend[-4]:
        return -1
    return 0


def rsi_recovery(closes):
    """RSI14 recovers through 30 in an uptrend, or below 70 in a downtrend."""
    if not valid(closes):
        return 0
    before, now = rsi(closes[:-1]), rsi(closes)
    trend = ema(closes, 200)
    if before <= 30 < now and closes[-1] > trend[-1] > trend[-4]:
        return 1
    if before >= 70 > now and closes[-1] < trend[-1] < trend[-4]:
        return -1
    return 0


STRATEGIES = {'trend-cross': trend_cross, 'rsi-recovery': rsi_recovery}

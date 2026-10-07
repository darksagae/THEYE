"""Forward-test Rise/Fall strategies on Deriv's live price feed.

Paper contracts, settled by Deriv's own rules on Deriv's own ticks:

  * a signal is read at the close of each 1-minute bar built from the tick
    stream; the contract's entry spot is the first tick after that close,
    which is how a real buy is filled
  * the exit spot is the last tick at or before entry + duration
  * Rise wins only if exit > entry, Fall only if exit < entry; equal loses
  * one open contract per (strategy, symbol, duration) at a time

Nothing here is bought. Deriv shows no contracts to the server this ran on
(it sees a US address), so it measures the strategies and leaves the payout
as a parameter of the report. Everything is fixed before the first tick: the
roster below was chosen on March-June 2026 history and checked on
July-August, and is not changed while the test runs.

    python3 engine.py OUTDIR
"""
import asyncio, csv, itertools, json, math, os, random, ssl, sys, time

import websockets

URL = os.environ.get('DERIV_WS', 'wss://red.derivws.com/websockets/v3?app_id=1089')
CA = os.environ.get('SSL_CERT_FILE', '/root/.ccr/ca-bundle.crt')
OUT = sys.argv[1] if len(sys.argv) > 1 else 'forward'

FOREX = ['frxEURUSD', 'frxGBPUSD', 'frxUSDJPY', 'frxAUDUSD', 'frxXAUUSD']
# Deriv's random-number indices. No strategy can beat a fair random walk;
# they are here as the control that proves the scoring is honest.
SYNTH = ['R_75', 'R_100', '1HZ100V']
DURATIONS = {s: (5, 15) for s in FOREX} | {s: (5,) for s in SYNTH}


# ----------------------------------------------------------- indicators

def rsi(c, n):
    if len(c) < n + 1:
        return None
    gain = loss = 0.0
    for i in range(1, n + 1):
        d = c[i] - c[i - 1]; gain += max(d, 0); loss += max(-d, 0)
    ag, al = gain / n, loss / n
    for i in range(n + 1, len(c)):
        d = c[i] - c[i - 1]
        ag = (ag * (n - 1) + max(d, 0)) / n; al = (al * (n - 1) + max(-d, 0)) / n
    return 100.0 if al == 0 else 100 - 100 / (1 + ag / al)


def bands(c, n, k):
    if len(c) < n:
        return None
    w = c[-n:]; m = sum(w) / n
    sd = math.sqrt(max(sum(x * x for x in w) / n - m * m, 0))
    return m - k * sd, m + k * sd


def ema_series(c, n):
    a = 2 / (n + 1); e = c[0]; out = []
    for x in c:
        e = a * x + (1 - a) * e; out.append(e)
    return out


def rev(value, lo, hi):
    return 0 if value is None else (1 if value < lo else -1 if value > hi else 0)


def s_rsi14_20_80(c):
    return rev(rsi(c, 14), 20, 80)


def s_rsi7_bb25(c):
    a = rev(rsi(c, 7), 20, 80); b = bands(c, 20, 2.5)
    if b is None or a == 0:
        return 0
    bb = 1 if c[-1] < b[0] else -1 if c[-1] > b[1] else 0
    return a if a == bb else 0


def s_bb20_3(c):
    b = bands(c, 20, 3.0)
    return 0 if b is None else (1 if c[-1] < b[0] else -1 if c[-1] > b[1] else 0)


def s_rsi7_15_85(c):
    return rev(rsi(c, 7), 15, 85)


def s_rsi14_30_70(c):
    return rev(rsi(c, 14), 30, 70)


def s_ema_cross(c):
    if len(c) < 60:
        return 0
    f, s = ema_series(c, 9), ema_series(c, 21)
    now, before = f[-1] - s[-1], f[-2] - s[-2]
    return 1 if now > 0 >= before else -1 if now < 0 <= before else 0


_rng = random.Random(20261001)


def s_coin(c):
    return _rng.choice((-1, 1))


STRATEGIES = {
    'RSI14 20/80': s_rsi14_20_80,            # the one that survived
    'RSI7 20/80 + BB20 2.5': s_rsi7_bb25,
    'BB20 3.0 reversal': s_bb20_3,
    'RSI7 15/85': s_rsi7_15_85,
    'RSI14 30/70': s_rsi14_30_70,
    'EMA 9/21 cross (control)': s_ema_cross,  # expected to lose
    'Coin flip (control)': s_coin,            # expected to lose the payout
}


# Round 3 (research/README.md): a separate test in its own directory, run with
# ROSTER=round3. Every rule of the 116,640 searched that reached 60% did so
# almost only in the hour after the 5 pm New York rollover; outside it the
# best was 54-56%. These rules are fixed before their first live tick.
_NY = None


def ny_hour(epoch):
    global _NY
    if _NY is None:
        from zoneinfo import ZoneInfo
        _NY = ZoneInfo('America/New_York')
    import datetime as _dt
    return _dt.datetime.fromtimestamp(epoch, _dt.timezone.utc).astimezone(_NY).hour


def _bb_extreme(n, k, rollover):
    """Fade a close beyond k standard deviations of the n-bar mean, only in the
    17:00-18:00 New York hour (rollover=True) or only outside it, from 07 UTC."""
    def f(c, bar_start):
        roll = ny_hour(bar_start) == 17
        if rollover != roll or (not rollover and (bar_start // 3600) % 24 < 7):
            return 0
        b = bands(c, n, k)
        return 0 if b is None else (1 if c[-1] < b[0] else -1 if c[-1] > b[1] else 0)
    f.timed = True
    return f


ROUND3 = {
    'BB20 3.0 NY 17-18h': _bb_extreme(20, 3.0, True),
    'BB20 3.5 NY 17-18h': _bb_extreme(20, 3.5, True),
    'BB50 3.5 NY 17-18h': _bb_extreme(50, 3.5, True),
    'BB20 3.5 other hours': _bb_extreme(20, 3.5, False),   # the same rule away from the rollover
    'Coin flip (control)': s_coin,
}
if os.environ.get('ROSTER') == 'round3':
    STRATEGIES = ROUND3
    SYNTH = []
    DURATIONS = {s: (15, 30) for s in FOREX}


# ----------------------------------------------------------------- feed

class Feed:
    def __init__(self):
        self.ids = itertools.count(1); self.wait = {}; self.ticks = asyncio.Queue()

    async def open(self):
        ctx = ssl.create_default_context(cafile=CA)
        self.ws = await websockets.connect(URL, ssl=ctx, open_timeout=30, ping_interval=20, max_size=2**24)
        self.reader = asyncio.create_task(self._read())

    async def _read(self):
        try:
            async for raw in self.ws:
                m = json.loads(raw)
                if m.get('msg_type') == 'tick' and 'tick' in m:
                    t = m['tick']; await self.ticks.put((t['symbol'], int(t['epoch']), float(t['quote'])))
                    continue
                f = self.wait.pop(m.get('req_id'), None)
                if f and not f.done():
                    f.set_result(m)
        finally:
            await self.ticks.put(None)

    async def ask(self, req, timeout=30):
        rid = next(self.ids); f = asyncio.get_running_loop().create_future(); self.wait[rid] = f
        await self.ws.send(json.dumps({**req, 'req_id': rid}))
        return await asyncio.wait_for(f, timeout)


# --------------------------------------------------------------- engine

class Engine:
    def __init__(self):
        os.makedirs(OUT, exist_ok=True)
        self.trades_path = f'{OUT}/trades.csv'
        self.state_path = f'{OUT}/open.json'
        new = not os.path.exists(self.trades_path)
        self.trades = open(self.trades_path, 'a', newline='')
        self.w = csv.writer(self.trades)
        if new:
            self.w.writerow(['strategy', 'symbol', 'minutes', 'side', 'signal_epoch', 'entry_epoch', 'entry',
                             'expiry_epoch', 'exit_epoch', 'exit', 'result'])
        self.bars = {}        # symbol -> list of closes (one per minute)
        self.minute = {}      # symbol -> minute of the bar being built
        self.last = {}        # symbol -> (epoch, quote) of the latest tick
        self.pending = []     # signals waiting for their entry tick
        self.open = self._load_open()
        self.log = open(f'{OUT}/engine.log', 'a')

    def say(self, *a):
        print(time.strftime('%Y-%m-%d %H:%M:%S'), *a, file=self.log, flush=True)

    def _load_open(self):
        try:
            return json.load(open(self.state_path))
        except Exception:
            return []

    def _save_open(self):
        json.dump(self.open, open(self.state_path + '.tmp', 'w')); os.replace(self.state_path + '.tmp', self.state_path)

    def busy(self, key):
        return any(o['key'] == key for o in self.open) or any(p['key'] == key for p in self.pending)

    def settle(self, o, exit_epoch, exit_spot):
        side = o['side']; move = exit_spot - o['entry']
        result = 'win' if side * move > 0 else 'loss'
        self.w.writerow([o['strategy'], o['symbol'], o['minutes'], 'RISE' if side > 0 else 'FALL', o['signal_epoch'],
                         o['entry_epoch'], o['entry'], o['expiry'], exit_epoch, exit_spot, result])
        self.trades.flush()

    async def seed(self, feed):
        for s in FOREX + SYNTH:
            r = await feed.ask({'ticks_history': s, 'style': 'candles', 'granularity': 60, 'count': 300, 'end': 'latest'})
            if 'error' in r:
                self.say('history refused', s, r['error'].get('message')); continue
            candles = r.get('candles', [])
            # Drop the last candle: it is still forming.
            self.bars[s] = [float(x['close']) for x in candles[:-1]]
            self.minute[s] = None
        self.say('seeded', {s: len(v) for s, v in self.bars.items()})

    async def settle_missed(self, feed):
        """Contracts whose expiry passed while disconnected: read the exit
        spot from Deriv's own tick history."""
        now = int(time.time()); keep = []
        for o in self.open:
            if o['expiry'] > now - 5:
                keep.append(o); continue
            r = await feed.ask({'ticks_history': o['symbol'], 'start': o['expiry'] - 120, 'end': o['expiry'], 'count': 5000})
            h = r.get('history') or {}
            pts = [(int(t), float(p)) for t, p in zip(h.get('times', []), h.get('prices', [])) if int(t) <= o['expiry']]
            if pts and pts[-1][0] >= o['entry_epoch']:
                self.settle(o, *pts[-1])
            else:
                self.say('voided (no exit tick)', o['key'])
        self.open = keep; self._save_open()

    def opened(self, contract):
        """A paper contract has its entry tick. demo.py buys it for real here."""

    async def connected(self, feed):
        """After every (re)connect. demo.py authorises the demo account here."""

    def on_tick(self, s, epoch, q):
        # 1. Fill anything waiting for its entry tick.
        for p in [p for p in self.pending if p['symbol'] == s]:
            self.pending.remove(p)
            o = {**p, 'entry_epoch': epoch, 'entry': q, 'expiry': epoch + 60 * p['minutes']}
            self.open.append(o)
            self.opened(o)
        # 2. Settle what has expired. The exit spot is the last tick at or
        #    before expiry, so a tick exactly on it counts and a later one
        #    does not.
        prev = self.last.get(s)
        for o in [o for o in self.open if o['symbol'] == s and epoch >= o['expiry']]:
            self.open.remove(o)
            if epoch == o['expiry']:
                self.settle(o, epoch, q)
            elif prev and o['entry_epoch'] <= prev[0] <= o['expiry']:
                self.settle(o, prev[0], prev[1])
            else:
                self.say('voided (gap over expiry)', o['key'])
        self.last[s] = (epoch, q)
        # 3. A new minute closes the previous bar: read every strategy.
        m = epoch // 60
        if self.minute.get(s) is None:
            self.minute[s] = m; self.building = getattr(self, 'building', {}); self.building[s] = q
        elif m > self.minute[s]:
            closes = self.bars.setdefault(s, [])
            closes.append(self.building[s]); del closes[:-400]
            for name, fn in STRATEGIES.items():
                sig = fn(closes, self.minute[s] * 60) if getattr(fn, 'timed', False) else fn(closes)
                if not sig:
                    continue
                for minutes in DURATIONS[s]:
                    key = f'{name}|{s}|{minutes}'
                    if not self.busy(key):
                        self.pending.append({'key': key, 'strategy': name, 'symbol': s, 'minutes': minutes,
                                             'side': sig, 'signal_epoch': epoch})
            self.minute[s] = m
        self.building[s] = q
        self._save_open()

    async def poll(self, feed):
        since = {s: int(time.time()) - 5 for s in FOREX + SYNTH}
        while True:
            for s in FOREX + SYNTH:
                r = await feed.ask({'ticks_history': s, 'start': since[s] + 1, 'end': 'latest',
                                    'count': 5000, 'style': 'ticks'})
                h = r.get('history') or {}
                for t, p in zip(h.get('times', []), h.get('prices', [])):
                    t = int(t)
                    if t > since[s]:
                        await feed.ticks.put((s, t, float(p))); since[s] = t
            await asyncio.sleep(3)

    async def run_once(self):
        feed = Feed(); await feed.open()
        try:
            await self.seed(feed)
            await self.settle_missed(feed)
            self.feed = feed
            await self.connected(feed)
            self.pending.clear(); self.minute = {}; self.last = {}
            # Deriv will not stream ticks to this server, but it serves tick
            # history. Reading it every few seconds loses nothing: each tick
            # carries its own time, so entry and expiry are settled on the
            # exact ticks however late they are read.
            poller = asyncio.create_task(self.poll(feed))
            self.say('streaming'); self.backoff = 5
            beat = time.time()
            while True:
                item = await asyncio.wait_for(feed.ticks.get(), 300)
                if item is None:
                    raise ConnectionError('feed closed')
                self.on_tick(*item)
                if time.time() - beat > 60:
                    open(f'{OUT}/heartbeat', 'w').write(str(int(time.time()))); beat = time.time()
        finally:
            if 'poller' in locals():
                poller.cancel()
            try:
                await feed.ws.close()
            except Exception:
                pass

    async def run(self):
        self.backoff = 5
        while True:
            try:
                await self.run_once()
            except Exception as e:  # reconnect on anything; the log says why
                self.say('reconnecting after', type(e).__name__, str(e)[:200])
                await asyncio.sleep(self.backoff); self.backoff = min(self.backoff * 2, 300)


if __name__ == '__main__':
    asyncio.run(Engine().run())

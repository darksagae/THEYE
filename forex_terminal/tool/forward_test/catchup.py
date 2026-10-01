"""Run the forward test over every tick since the last run, then stop.

    python3 catchup.py OUTDIR

The live engine needs a process that stays up, which the environment this
was built in does not allow for long. It does not need one: Deriv keeps
every tick, and each carries its own time, so replaying the ticks since the
last run produces exactly the contracts the live engine would have, with no
gap. All the engine's state -- bars, the bar being built, signals waiting
for their entry tick, open contracts -- is saved between runs.
"""
import asyncio, json, os, time

import engine
from engine import Engine, Feed, FOREX, SYNTH

# Seconds per history request, sized so a window holds well under Deriv's
# 5,000-tick cap; a window that comes back full is split, so none is lost.
WINDOW = {'R_75': 7200, 'R_100': 7200, '1HZ100V': 3600}
FOREX_WINDOW = 3600
PARALLEL = 4   # history requests in flight at once
# Optional: replay only up to this epoch (a fixed past period), and stop
# after this many seconds of work, saving state, so a long replay can be run
# in pieces. Run again to continue.
REPLAY_END = int(os.environ.get('REPLAY_END', '0')) or None
DEADLINE = float(os.environ.get('DEADLINE', '0')) or None


class Catchup(Engine):
    def __init__(self):
        super().__init__()
        self.path = f'{engine.OUT}/catchup.json'

    def _save_open(self):
        # Saved once per symbol rather than on every tick of a replay.
        if getattr(self, 'saving', True):
            super()._save_open()

    def load(self):
        try:
            s = json.load(open(self.path))
        except FileNotFoundError:
            return None
        self.bars, self.minute, self.building = s['bars'], s['minute'], s['building']
        self.last = {k: tuple(v) for k, v in s['last'].items()}
        self.pending = s['pending']
        return s['since']

    def save(self, since):
        s = dict(since=since, bars=self.bars, minute=self.minute, building=self.building,
                 last=self.last, pending=self.pending)
        json.dump(s, open(self.path + '.tmp', 'w')); os.replace(self.path + '.tmp', self.path)
        self._save_open()

    async def first_run(self, feed):
        # Pick up where the live engine left off: its heartbeat is the last
        # moment it is known to have processed ticks.
        try:
            start = int(open(f'{engine.OUT}/heartbeat').read())
        except Exception:
            start = int(time.time()) - 60
        self.building = {}
        for s in FOREX + SYNTH:
            r = await feed.ask({'ticks_history': s, 'style': 'candles', 'granularity': 60,
                                'count': 300, 'end': start})
            closes = [float(c['close']) for c in r.get('candles', []) if int(c['epoch']) + 60 <= start]
            self.bars[s] = closes
            self.minute[s] = None
        # Contracts still open when the live engine stopped settle from
        # history like any other.
        await self.settle_missed(feed)
        self.say('catch-up: first run from', time.strftime('%H:%M:%S', time.gmtime(start)))
        return {s: start for s in FOREX + SYNTH}

    async def fetch(self, feed, s, lo, hi):
        """Every tick in (lo, hi], whatever it takes: waits out Deriv's rate
        limit, and splits a window that hit the 5,000-tick cap."""
        delay = 15
        while True:
            r = await feed.ask({'ticks_history': s, 'start': lo + 1, 'end': hi, 'count': 5000, 'style': 'ticks'}, timeout=60)
            err = r.get('error')
            if not err:
                break
            if err.get('code') == 'RateLimit':
                await asyncio.sleep(delay); delay = min(delay * 2, 120); continue
            raise RuntimeError(f"history refused {s}: {err.get('message')}")
        h = r.get('history') or {}
        ticks = [(int(e), float(p)) for e, p in zip(h.get('times', []), h.get('prices', []))]
        if len(ticks) >= 5000 and hi - lo > 60:
            mid = (lo + hi) // 2
            return await self.fetch(feed, s, lo, mid) + await self.fetch(feed, s, mid, hi)
        return ticks

    async def run(self):
        feed = Feed(); await feed.open()
        try:
            since = self.load() or await self.first_run(feed)
            now = REPLAY_END or int(time.time()) - 3
            stop_at = time.time() + DEADLINE if DEADLINE else None
            engine._rng.seed(now + min(since.values()))  # a fresh coin for each run, not a repeat
            self.saving = False
            count = 0
            for s in FOREX + SYNTH:
                t = since[s]
                while t < now:
                    if stop_at and time.time() > stop_at:
                        break
                    # Several windows asked for at once, then replayed in
                    # order: the wait is the network, not the arithmetic.
                    spans = []
                    a = t; width = WINDOW.get(s, FOREX_WINDOW)
                    while a < now and len(spans) < PARALLEL:
                        spans.append((a, min(a + width, now))); a = spans[-1][1]
                    try:
                        batches = await asyncio.gather(*[self.fetch(feed, s, lo, hi) for lo, hi in spans])
                    except RuntimeError as e:
                        self.say('catch-up:', e); break
                    for (lo, hi), ticks in zip(spans, batches):
                        for e, p in ticks:
                            if e > t:
                                self.on_tick(s, e, p); count += 1; t = e
                        t = max(t, hi)
                    since[s] = t
                self.saving = True; self.save(since); self.saving = False
            reached = min(since.values())
            self.say(f'catch-up: {count} ticks replayed; every symbol is complete up to',
                     time.strftime('%Y-%m-%d %H:%M:%S', time.gmtime(reached)),
                     '(done)' if reached >= now else '(more to do: run again)')
            open(f'{engine.OUT}/heartbeat', 'w').write(str(reached))
        finally:
            await feed.ws.close()


if __name__ == '__main__':
    asyncio.run(Catchup().run())

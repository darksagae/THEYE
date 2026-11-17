"""Opt-in Deriv market-data paper scalper. Has NO authorize/buy/sell path.

Existing forward_test engine and Flutter live adapter are not changed.
"""
import argparse
import asyncio
import csv
import json
import math
import os
from pathlib import Path
import sqlite3
import ssl
import time

from strategies import STRATEGIES


class PaperDesk:
    """One paper exposure, including pending entries; persisted atomically.

    Paper outcomes assume fixed expiry and a scenario payout; never actual
    Deriv fills/payouts. An expiry gap or restart with exposure pauses trading.
    """
    def __init__(self, database, strategy, symbol='frxEURUSD', initial_balance=1000.0):
        if strategy not in STRATEGIES or symbol not in ('frxEURUSD', 'frxGBPUSD'):
            raise ValueError('unknown strategy or unsupported real-FX symbol')
        if not math.isfinite(initial_balance) or initial_balance <= 0:
            raise ValueError('initial balance must be positive and finite')
        self.db = sqlite3.connect(database)
        self.db.execute('CREATE TABLE IF NOT EXISTS state(id INTEGER PRIMARY KEY CHECK(id=1), body TEXT NOT NULL)')
        self.db.execute('CREATE TABLE IF NOT EXISTS events(id INTEGER PRIMARY KEY, kind TEXT NOT NULL, body TEXT NOT NULL)')
        row = self.db.execute('SELECT body FROM state WHERE id=1').fetchone()
        self.s = json.loads(row[0]) if row else dict(strategy=strategy, symbol=symbol, balance=initial_balance,
            day='', day_start=initial_balance, pnl=0.0, streak=0, cooldown_until=0, paused='',
            pending=None, position=None, bars=[], minute=None, building=None, last_epoch=None)
        if self.s['strategy'] != strategy or self.s['symbol'] != symbol:
            self.db.close()
            raise ValueError('use a different database for a different strategy/symbol')
        if self.s['pending'] or self.s['position']:
            self.s['paused'] = 'Restart with outstanding paper exposure; reconcile before starting a fresh run.'
        self._persist()

    def _event(self, kind, **body):
        self.db.execute('INSERT INTO events(kind,body) VALUES (?,?)', (kind, json.dumps(body, allow_nan=False)))

    def _persist(self):
        self.db.execute('INSERT OR REPLACE INTO state VALUES (1,?)', (json.dumps(self.s, allow_nan=False),))
        self.db.commit()

    def seed(self, candles, now):
        # Only complete one-minute bars, exactly adjacent and ending just before now.
        rows = sorted((int(x['epoch']), float(x['close'])) for x in candles if int(x['epoch']) + 60 <= now)
        rows = rows[-300:]
        if len(rows) < 204 or any(not math.isfinite(q) or q <= 0 for _, q in rows):
            raise ValueError('need at least 204 valid, completed one-minute candles')
        if any(b[0] - a[0] != 60 for a, b in zip(rows, rows[1:])) or rows[-1][0] != int(now) // 60 * 60 - 60:
            raise ValueError('history is stale or has gaps; wait for contiguous current market data')
        self.s.update(bars=[q for _, q in rows], minute=None, building=None, last_epoch=None, seed_last_minute=rows[-1][0] // 60)
        self._persist()

    def eligible(self, epoch):
        s = self.s
        return not (s['paused'] or s['pending'] or s['position'] or epoch < s['cooldown_until']
                    or s['pnl'] <= -0.02 * s['day_start'] or s['balance'] <= 0)

    def tick(self, epoch, quote, received_at):
        epoch = int(epoch)
        if not math.isfinite(quote) or quote <= 0 or not 0 <= received_at - epoch <= 10:
            return False  # Never turn delayed historical ticks into present-time entries.
        s = self.s
        last = s['last_epoch']
        if last is not None and epoch <= last:
            return False
        with self.db:
            if s['paused']:
                return False
            day = time.strftime('%Y-%m-%d', time.gmtime(epoch))
            if s['day'] != day:
                s.update(day=day, day_start=s['balance'], pnl=0.0)
            # Resolve only an observable near-expiry quote; never guess across a data gap.
            o = s['position']
            if o and epoch >= o['expiry']:
                if epoch - o['expiry'] > 5:
                    s['paused'] = 'Missing price near paper expiry; unresolved exposure retained.'
                    self._event('paused', epoch=epoch, reason=s['paused'])
                else:
                    won = o['side'] * (quote - o['entry']) > 0
                    net = o['stake'] * (0.9 if won else -1.0)  # hypothetical total payout 1.90x
                    s['balance'] += net
                    s['pnl'] += net
                    s['streak'] = 0 if won else s['streak'] + 1
                    if s['streak'] >= 3:
                        s['cooldown_until'] = epoch + 1800
                    self._event('paper-settlement', epoch=epoch, quote=quote, net=net, won=won,
                                assumed_payout=1.9, **o)
                    s['position'] = None
            if s['paused']:
                self._persist()
                return True
            # A signal reserves the sole slot immediately, before any fill.
            p = s['pending']
            if p:
                if epoch - p['signal_epoch'] > 10:
                    self._event('entry-expired', **p)
                    s['pending'] = None
                elif epoch > p['signal_epoch']:
                    stake = min(1.0, s['balance'] * 0.0025)
                    # Worst-case stake must fit inside the remaining daily loss budget.
                    budget = 0.02 * s['day_start'] + s['pnl']
                    if stake > budget or stake <= 0:
                        self._event('entry-refused', reason='daily risk budget', **p)
                    else:
                        s['position'] = dict(**p, entry_epoch=epoch, entry=quote, expiry=epoch + 300, stake=stake)
                        self._event('paper-entry', **s['position'])
                    s['pending'] = None
            minute = epoch // 60
            if s['minute'] is None:
                # Close-only signals need a fresh closing tick, not the minute's open.
                seeded = s.pop('seed_last_minute', None)
                if seeded is not None and minute != seeded + 1:
                    s['bars'] = []
                s.update(minute=minute, building=quote)
            elif minute > s['minute']:
                gap = minute - s['minute'] != 1 or (last is not None and epoch - last > 10)
                if gap:
                    s['bars'] = []  # Require fresh warm-up after an interrupted stream.
                else:
                    s['bars'].append(s['building'])
                    del s['bars'][:-400]
                    side = STRATEGIES[s['strategy']](s['bars'])
                    if side and self.eligible(epoch):
                        s['pending'] = dict(side=side, signal_epoch=epoch)
                        self._event('signal', strategy=s['strategy'], symbol=s['symbol'], **s['pending'])
                s.update(minute=minute)
            s.update(building=quote, last_epoch=epoch)
            self._persist()
        return True

    def summary(self):
        return {k: self.s[k] for k in ('strategy', 'symbol', 'balance', 'pnl', 'paused', 'pending', 'position')}

    def close(self):
        self.db.close()


class PublicFeed:
    """Data-only allowlist: even callers cannot submit account/order requests."""
    def __init__(self, socket):
        self.socket, self.counter = socket, 0

    async def ask(self, payload):
        if set(payload) - {'ticks_history', 'end', 'start', 'count', 'style', 'granularity', 'req_id'}:
            raise ValueError('only public historical market data is allowed')
        if 'ticks_history' not in payload:
            raise ValueError('ticks_history is required')
        self.counter += 1
        await self.socket.send(json.dumps({**payload, 'req_id': self.counter}))
        while True:
            reply = json.loads(await asyncio.wait_for(self.socket.recv(), 20))
            if reply.get('req_id') == self.counter:
                if 'error' in reply:
                    raise RuntimeError(reply['error'].get('message', 'market data refused'))
                return reply


async def watch(desk, seconds):
    import websockets
    context = ssl.create_default_context(cafile=os.environ.get('SSL_CERT_FILE') or None)
    # Matches the repo's working alternate endpoint. No token is read or sent.
    async with websockets.connect('wss://red.derivws.com/websockets/v3?app_id=1089',
            ssl=context, open_timeout=20, close_timeout=3) as socket:
        feed = PublicFeed(socket)
        symbol = desk.s['symbol']
        requested_at = time.time()
        candles = await feed.ask(dict(ticks_history=symbol, end='latest', count=300, style='candles', granularity=60))
        desk.seed(candles.get('candles', []), requested_at)
        until = time.monotonic() + seconds
        since = int(time.time()) - 2
        while time.monotonic() < until:
            r = await feed.ask(dict(ticks_history=symbol, start=since + 1, end='latest', count=1000, style='ticks'))
            h = r.get('history', {})
            now = time.time()
            for epoch, quote in zip(h.get('times', []), h.get('prices', [])):
                epoch = int(epoch)
                if epoch > since:
                    desk.tick(epoch, float(quote), now)
                    since = epoch
            await asyncio.sleep(min(2, max(0, until - time.monotonic())))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--strategy', choices=STRATEGIES, default='trend-cross')
    parser.add_argument('--symbol', choices=['frxEURUSD', 'frxGBPUSD'], default='frxEURUSD')
    parser.add_argument('--database', default='scalping-paper.sqlite')
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument('--watch', action='store_true', help='public-data paper observation, no broker orders')
    mode.add_argument('--ticks-csv', help='replay epoch,quote,received_at; optional --seed-csv epoch,close')
    parser.add_argument('--seed-csv')
    parser.add_argument('--seconds', type=int, default=60)
    args = parser.parse_args()
    if not 1 <= args.seconds <= 86400:
        parser.error('--seconds must be between 1 and 86400')
    desk = PaperDesk(args.database, args.strategy, args.symbol)
    try:
        if args.watch:
            asyncio.run(watch(desk, args.seconds))
        else:
            with open(args.ticks_csv, newline='') as f:
                rows = list(csv.DictReader(f))
            if args.seed_csv and rows:
                with open(args.seed_csv, newline='') as f:
                    desk.seed(list(csv.DictReader(f)), float(rows[0]['received_at']))
            for row in rows:
                desk.tick(int(row['epoch']), float(row['quote']), float(row['received_at']))
        print(json.dumps(dict(mode='PAPER ONLY — assumed payouts, no broker fills', **desk.summary()), indent=2))
    finally:
        desk.close()


if __name__ == '__main__':
    main()

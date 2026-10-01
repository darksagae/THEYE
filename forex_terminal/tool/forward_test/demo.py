"""The forward test, with every signal also bought on a Deriv DEMO account.

    DERIV_TOKEN=... python3 demo.py OUTDIR

Everything engine.py does still happens: the paper contract is the
reference. On top of it, each paper contract is priced and bought for real
on the practice account, and settled from Deriv's own record, so the
results carry Deriv's actual payouts and actual fills.

Guard rails, all fixed here rather than configurable from outside:

  * the account must say it is virtual (is_virtual = 1, login VRTC...). A
    real-money token is refused and nothing is bought -- the paper test runs
    on alone
  * one fixed stake per contract, DEMO_STAKE (default 1)
  * the token is read from the environment, never printed, never written
"""
import asyncio, csv, os, time

import engine
from engine import Engine

STAKE = float(os.environ.get('DEMO_STAKE', '1'))
TOKEN = os.environ.get('DERIV_TOKEN', '').strip()

ORDERS = ['key', 'strategy', 'symbol', 'minutes', 'side', 'signal_epoch', 'paper_entry_epoch',
          'contract_id', 'stake', 'payout', 'bought_at', 'error']
SETTLED = ['contract_id', 'strategy', 'symbol', 'minutes', 'side', 'stake', 'payout', 'entry_spot',
           'exit_spot', 'sell_price', 'profit', 'result', 'settled_at']


def _writer(path, header):
    new = not os.path.exists(path)
    f = open(path, 'a', newline=''); w = csv.writer(f)
    if new:
        w.writerow(header); f.flush()
    return f, w


class DemoEngine(Engine):
    def __init__(self):
        super().__init__()
        self.of, self.ow = _writer(f'{engine.OUT}/demo_orders.csv', ORDERS)
        self.sf, self.sw = _writer(f'{engine.OUT}/demo_settled.csv', SETTLED)
        self.armed = False
        self.waiting = {}  # contract_id -> order row awaiting settlement
        self.settler = None

    async def connected(self, feed):
        self.armed = False
        if not TOKEN:
            self.say('demo: no DERIV_TOKEN, paper only'); return
        r = await feed.ask({'authorize': TOKEN})
        if 'error' in r:
            self.say('demo: authorise refused:', r['error'].get('code'), r['error'].get('message')); return
        a = r['authorize']
        if a.get('is_virtual') != 1 or not str(a.get('loginid', '')).startswith('VRTC'):
            self.say('demo: REFUSED - this token is for a real-money account', a.get('loginid'), '- nothing will be bought')
            return
        self.currency = a.get('currency') or 'USD'
        self.armed = True
        self.say('demo: armed on', a.get('loginid'), 'balance', a.get('balance'), self.currency, 'stake', STAKE)
        if self.settler:
            self.settler.cancel()
        self.settler = asyncio.create_task(self.settle_loop(feed))

    def opened(self, o):
        # Every strategy, controls included: a control's real payouts are part
        # of the proof that the scoring is fair.
        if self.armed:
            asyncio.get_running_loop().create_task(self.buy(o))

    async def buy(self, o):
        row = dict(key=o['key'], strategy=o['strategy'], symbol=o['symbol'], minutes=o['minutes'],
                   side='RISE' if o['side'] > 0 else 'FALL', signal_epoch=o['signal_epoch'],
                   paper_entry_epoch=o['entry_epoch'], contract_id='', stake=STAKE, payout='',
                   bought_at='', error='')
        try:
            p = await self.feed.ask({'proposal': 1, 'amount': STAKE, 'basis': 'stake',
                                     'contract_type': 'CALL' if o['side'] > 0 else 'PUT',
                                     'currency': self.currency, 'duration': o['minutes'],
                                     'duration_unit': 'm', 'symbol': o['symbol']})
            if 'error' in p:
                row['error'] = 'proposal: ' + p['error'].get('message', '')
            else:
                q = p['proposal']
                b = await self.feed.ask({'buy': q['id'], 'price': q['ask_price']})
                if 'error' in b:
                    row['error'] = 'buy: ' + b['error'].get('message', '')
                else:
                    row.update(contract_id=b['buy']['contract_id'], stake=b['buy']['buy_price'],
                               payout=b['buy'].get('payout', q.get('payout')), bought_at=int(time.time()))
                    self.waiting[int(row['contract_id'])] = {**row, 'expiry': o['expiry']}
        except Exception as e:
            row['error'] = f'{type(e).__name__}: {e}'[:200]
        self.ow.writerow([row[k] for k in ORDERS]); self.of.flush()
        if row['error']:
            self.say('demo order not placed:', o['key'], row['error'])

    async def settle_loop(self, feed):
        while True:
            await asyncio.sleep(20)
            now = time.time()
            for cid, row in list(self.waiting.items()):
                if now < row['expiry'] + 5:
                    continue
                r = await feed.ask({'proposal_open_contract': 1, 'contract_id': cid})
                c = r.get('proposal_open_contract') or {}
                if not c.get('is_sold'):
                    continue
                profit = float(c.get('profit', 0))
                self.sw.writerow([cid, row['strategy'], row['symbol'], row['minutes'], row['side'], c.get('buy_price'),
                                  c.get('payout'), c.get('entry_spot'), c.get('exit_spot'), c.get('sell_price'),
                                  profit, 'win' if profit > 0 else 'loss', int(c.get('sell_time') or now)])
                self.sf.flush()
                del self.waiting[cid]


if __name__ == '__main__':
    asyncio.run(DemoEngine().run())

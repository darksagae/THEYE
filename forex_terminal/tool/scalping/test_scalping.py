import asyncio
import json
import math
from pathlib import Path
import tempfile
import time
import unittest
from unittest.mock import patch

from strategies import ema, rsi, trend_cross, rsi_recovery
from paper import PaperDesk, PublicFeed


class Signals(unittest.TestCase):
    def test_ema_hand_calculation(self):
        self.assertEqual(ema([1, 2, 3], 3), [1, 1.5, 2.25])

    def test_rsi_wilder_initial_and_flat(self):
        self.assertEqual(rsi([1.0] * 30), 50)
        self.assertEqual(rsi(list(range(1, 31))), 100)
        self.assertEqual(rsi(list(range(30, 0, -1))), 0)
        self.assertAlmostEqual(rsi([1, 2, 1, 2], 2), 75)

    def test_warmup_and_invalid_data(self):
        for fn in [trend_cross, rsi_recovery]:
            for prices in [[1.0] * 203, [1.0] * 204, [1.0] * 203 + [float('nan')], [1.0] * 203 + [float('inf')]]:
                self.assertEqual(fn(prices), 0)

    def test_cross_fires_once_in_trend_and_is_symmetric(self):
        prices = [1 + i * .001 for i in range(230)] + [1.23 - i * .0015 for i in range(16)] + [1.21 + i * .003 for i in range(12)]
        signals = [(i, trend_cross(prices[:i])) for i in range(204, len(prices) + 1)]
        buys = [i for i, s in signals if s == 1]
        self.assertEqual(len(buys), 1)
        inverted = [3 - p for p in prices]
        self.assertEqual(trend_cross(inverted[:buys[0]]), -1)
        self.assertEqual(trend_cross(prices[:buys[0] + 1]), 0)

    def test_rsi_recovery_not_just_oversold(self):
        prices = [1 + i * .001 for i in range(240)] + [1.239 - i * .002 for i in range(15)]
        self.assertLess(rsi(prices), 30)
        self.assertEqual(rsi_recovery(prices), 0)
        prices.append(prices[-1] + .006)
        self.assertEqual(rsi_recovery(prices), 1)
        self.assertEqual(rsi_recovery([3 - p for p in prices]), -1)


class Paper(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.file = str(Path(self.temp.name) / 'run.sqlite')
        self.desk = PaperDesk(self.file, 'trend-cross')

    def tearDown(self):
        self.desk.close()
        self.temp.cleanup()

    def events(self, kind):
        return [json.loads(x[0]) for x in self.desk.db.execute('SELECT body FROM events WHERE kind=?', (kind,))]

    def tick(self, t, q=1.1):
        return self.desk.tick(t, q, t)

    def test_pending_reserves_slot_and_fill_uses_next_tick(self):
        with patch.dict('paper.STRATEGIES', {'trend-cross': lambda _: 1}):
            self.tick(6000)
            self.tick(6059)
            self.tick(6060)
            self.assertIsNotNone(self.desk.s['pending'])
            self.assertIsNone(self.desk.s['position'])
            self.assertFalse(self.desk.eligible(6060))
            self.tick(6061, 1.11)
            self.assertEqual(self.desk.s['position']['entry_epoch'], 6061)
            self.assertEqual(self.desk.s['position']['entry'], 1.11)
            self.tick(6119)
            self.tick(6120)
            self.assertEqual(len(self.events('signal')), 1)
            self.assertEqual(len(self.events('paper-entry')), 1)

    def test_stale_future_duplicate_and_bad_prices_cannot_enter(self):
        for t, q, received in [(1, 1., 12), (20, 1., 19), (20, math.nan, 20), (20, -1., 20)]:
            self.assertFalse(self.desk.tick(t, q, received))
        self.assertTrue(self.tick(6000))
        self.assertFalse(self.tick(6000))

    def test_pending_expires_without_late_fill(self):
        self.desk.s['pending'] = dict(side=1, signal_epoch=6000)
        self.tick(6011)
        self.assertIsNone(self.desk.s['position'])
        self.assertIsNone(self.desk.s['pending'])

    def test_restart_with_position_remains_paused(self):
        self.desk.s['position'] = dict(side=1, signal_epoch=6000, entry_epoch=6001, entry=1.1, expiry=6301, stake=1)
        self.desk._persist()
        self.desk.close()
        self.desk = PaperDesk(self.file, 'trend-cross')
        self.assertTrue(self.desk.s['paused'])
        self.assertFalse(self.tick(6400))
        self.assertIsNotNone(self.desk.s['position'])

    def test_missing_expiry_quote_pauses_instead_of_inventing_profit(self):
        self.desk.s['position'] = dict(side=1, signal_epoch=6000, entry_epoch=6001, entry=1.1, expiry=6301, stake=1)
        self.tick(6307, 1.2)
        self.assertTrue(self.desk.s['paused'])
        self.assertEqual(self.events('paper-settlement'), [])
        self.assertIsNotNone(self.desk.s['position'])

    def test_paper_win_and_tie_loss_are_explicit_hypotheses(self):
        for q, expected in [(1.2, .9), (1.1, -1)]:
            self.desk.s['position'] = dict(side=1, signal_epoch=6000, entry_epoch=6001, entry=1.1, expiry=6301, stake=1)
            self.desk.s['last_epoch'] = None
            self.tick(6301, q)
            self.assertAlmostEqual(self.events('paper-settlement')[-1]['net'], expected)
            self.assertEqual(self.events('paper-settlement')[-1]['assumed_payout'], 1.9)

    def test_daily_budget_and_cooldown_block_new_entries(self):
        self.desk.s.update(day_start=1000, pnl=-20)
        self.assertFalse(self.desk.eligible(6000))
        self.desk.s.update(pnl=0, cooldown_until=6010)
        self.assertFalse(self.desk.eligible(6000))
        self.assertTrue(self.desk.eligible(6010))

    def test_gap_invalidates_indicator_warmup(self):
        self.desk.s['bars'] = [1.] * 250
        self.tick(6000)
        self.tick(6180)
        self.assertEqual(self.desk.s['bars'], [])

    def test_history_drops_incomplete_bar_and_rejects_stale_seed(self):
        rows = [dict(epoch=i * 60, close=1.) for i in range(1, 301)]
        self.desk.seed(rows, 18001)
        self.assertEqual(len(self.desk.s['bars']), 299)
        with self.assertRaises(ValueError):
            self.desk.seed(rows, 18180)

    def test_wrong_symbol_or_account_switch_database_rejected(self):
        with self.assertRaises(ValueError):
            PaperDesk(':memory:', 'trend-cross', symbol='R_100')
        with self.assertRaises(ValueError):
            PaperDesk(self.file, 'rsi-recovery')

    def test_remaining_daily_budget_rejects_full_new_stake(self):
        self.desk.s.update(day=time.strftime('%Y-%m-%d', time.gmtime(6001)), day_start=1000, pnl=-19.5,
                           pending=dict(side=1, signal_epoch=6000))
        self.tick(6001)
        self.assertIsNone(self.desk.s['position'])
        self.assertEqual(len(self.events('entry-refused')), 1)

    def test_third_loss_starts_cooldown(self):
        for expiry in [6301, 6601, 6901]:
            self.desk.s['position'] = dict(side=1, signal_epoch=expiry-301, entry_epoch=expiry-300,
                                          entry=1.1, expiry=expiry, stake=1)
            self.tick(expiry, 1.0)
        self.assertEqual(self.desk.s['streak'], 3)
        self.assertFalse(self.desk.eligible(6902))
        self.assertTrue(self.desk.eligible(8701))

    def test_utc_midnight_starts_a_new_daily_budget(self):
        self.desk.s.update(day='1970-01-01', day_start=1000, pnl=-20, balance=980)
        self.tick(86400)
        self.assertEqual(self.desk.s['pnl'], 0)
        self.assertEqual(self.desk.s['day_start'], 980)
        self.assertTrue(self.desk.eligible(86400))

    def test_transport_refuses_order_and_authentication_messages(self):
        feed = PublicFeed(None)
        for payload in [{'buy': 'abc', 'price': 1}, {'authorize': 'not-a-real-token'}, {'sell': 1}, {'ticks_history': 'frxEURUSD', 'buy': 1}]:
            with self.assertRaises(ValueError):
                asyncio.run(feed.ask(payload))


if __name__ == '__main__':
    unittest.main()

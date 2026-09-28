# Forex Terminal

A THEYE trading desk. Built on **`shared/theye_pos`** (company profile,
sign-in, sidebar shell, audit trail, double-entry books) and
**`shared/theye_ui`** (the glass/liquid theme and its widgets), so it looks and
behaves like every other THEYE product.

It is the one product in the estate that **cannot work offline**. Every other
one claims to work with the internet off; this one needs a socket open to
trade. It degrades rather than dies — cached candles, the journal, the books
and the audit trail all work with the line down — but the live half is live.

It is also the one that **spends real money**, so the safety below is part of
the product rather than decoration around it.

## What is here

```
forex_terminal/
├── lib/
│   ├── main.dart                    wires TheyeStorage + Ledger + the desk
│   ├── brokers/                     broker.dart is the interface; deriv and
│   │                                replay are the two implementations
│   ├── trading/desk.dart            every order in the product goes through it
│   ├── db/forex_terminal_database.dart
│   ├── widgets/candle_chart.dart    a CustomPainter, not a charting package
│   └── screens/                     one file per sidebar tab
├── tool/seed_demo.dart              a month of practice trades, for screenshots
├── tool/broker_check.dart           prove it against a real account
├── linux/ macos/ windows/
└── test/
```

The eight tables every THEYE product has — `staff`, `shifts`,
`drawer_reconciliations`, `expenses`, `audit_log`, `accounts`,
`journal_entries`, `journal_lines` — come from `PosCoreSchema.create()`. So do
the Books, Audit and Staff screens.

## The broker seam

`lib/brokers/broker.dart` is the point of the whole product. A broker is
**transport, not policy**: it does not read the database, does not know about
risk limits and does not decide whether an order is allowed. `TradingDesk`
does all of that first. An adapter that enforced a rule of its own would be a
rule the next adapter silently dropped.

- **`DerivBroker`** — Deriv over its public WebSocket API, the live one.
- **`ReplayBroker`** — a deterministic fixture. This is how the risk rules, the
  P&L arithmetic, the chart and every screen are tested and photographed with
  no credential, no network and no money. It can never report a live account,
  so nothing built on it can arm live trading by accident.

**What Deriv's open API actually trades.** It is a *contracts* API — buy a
CALL or a PUT with a stake and a duration, sell it back before expiry. That is
real trading with real money, and it is not spot-FX lot trading; Deriv's
MT5-style spot accounts sit behind Deriv MT5, which publishes no
cross-platform API a desktop app may use. `tool/broker_check.dart` prints the
offering for your own account so the question is answered by the broker rather
than by this paragraph. If spot positions are wanted, the interface above is
the seam a second adapter goes behind, and no screen changes.

## Safety

- **Demo by default.** The product is fully usable having never seen a live
  token.
- **Live needs intent.** Arming it is a deliberate switch under Risk, and the
  shell wears a red band the whole time it is armed. `is_virtual` comes from
  the broker, never from anything typed.
- **The limits are enforced in `TradingDesk.place()`**, below the UI: a daily
  loss cap, a maximum position size and a maximum open-position count. A
  breach refuses the order, says why, and writes an audit row. Enforced in a
  screen it would be theatre — the next screen would not go through it.
- **Limits that scale with the account.** No single stake may be more than a
  share of the balance (2% by default), and the day's loss cap also applies
  as a share of the balance the day opened on (5%). The lower of the fixed
  and the percentage figure wins.
- **A pause after a losing run.** After three losses in a row, trading stops
  for thirty minutes. The trade taken to win it back is the one that turns a
  bad hour into a bad month.
- **Live waits for practice to show an edge.** A live order is refused until
  200 practice trades are on record and, taken together, made money. The
  Risk screen shows that record — win rate, the win rate needed to break
  even, average win and loss, per-trade expectancy — and will not arm live
  trading before it qualifies. Every one of these can be set, and 0 turns it
  off.
- **Every buy is priced first.** The ticket asks the desk for a quote, which
  runs the rules before the broker is asked. For a fixed-payout contract it
  shows the stake, what winning pays, the loss if wrong and the win rate
  needed to break even (about 53% at Deriv's usual 1.9x), and nothing is
  bought until that is confirmed. If the payout has fallen by the time of
  buying, the adapter refuses rather than filling at the worse price.
- **Deriv is watched, not only asked.** While connected, the adapter reads the
  portfolio, the balance and every contract that has left it every few
  seconds. Positions reach the desk whichever screen is open, so the
  open-position limit and Ctrl+Shift+K work. Contracts that expire are filed
  as trades with Deriv's own profit, so the day's loss cap counts them. A
  contract sold by hand and then seen leaving is filed once, not twice.
- **Every order attempt is written down**, including the ones that were never
  sent. The row that explains why money did *not* move is the one somebody
  will come looking for.
- **Ctrl+Shift+K** closes every position and disconnects.
- No signals, no advice, no auto-trading, no copy-trading. The product records
  and executes what the trader decides.

## Money

A closed position files a `trades` row and posts a balanced double-entry
journal in the same step, in the database method rather than the screen — a
profit debits cash and credits sales; a loss debits operating expense and
credits cash; commission and swap are their own legs so a desk that is
profitable before costs and unprofitable after can see which it is. The shared
Books screen then works with no code of its own.

**Practice trades stay out of the books.** Posting them would put figures in
the owner's profit and loss that no bank statement will ever agree with.

## Proving it against a real account

```bash
cp .env.example .env         # then fill in DERIV_APP_ID and DERIV_TOKEN
flutter test tool/broker_check.dart
```

With `DERIV_TRADE` unset the check is entirely read-only: it authorises, says
whether the account is practice or real money, reads the offering, the
contract types, candles, ticks and the portfolio. Setting `DERIV_TRADE=1`,
`DERIV_CONFIRM_ACCOUNT` to your login id typed back, and — on a real account —
`DERIV_REAL_MONEY=yes` places one minimum-stake order through the desk and
sells it back, then prints the trade row, the ledger lines and the audit rows
it produced.

It goes through `TradingDesk` on purpose. A script that placed its own order
would prove Deriv works and prove nothing about the product.

`.env` is git-ignored, the token is never printed and never written to the
database, and the app itself keeps credentials in the operating system's
keychain rather than in `~/Theye`.

## First run

The setup wizard asks for the company, contact details and currency, then
hands over to sign-in. **Username `manager`, password `manager`** — change it
immediately from the Staff screen; anyone who can reach the machine can sign
in until you do.

Data lives in a deliberately visible folder — `%PUBLIC%\Theye\ForexTerminal`
on Windows, `~/Theye/ForexTerminal` elsewhere — so it can be found and backed
up without being talked through a hidden path. Broker credentials are the one
thing that does **not** live there.

`flutter test tool/seed_demo.dart` fills a practice desk — a month of closed
trades with a losing week inside a winning month, two open positions, cached
bars for every pair and timeframe, and an order history containing a refusal.

## Build

```bash
export PATH="$HOME/flutter/bin:$PATH"   # Flutter 3.38.3, pinned in .metadata
flutter pub get
flutter analyze && flutter test
flutter build linux --release
export DISPLAY=:1 && flutter run -d linux
```

Windows builds run in `.github/workflows/build-windows.yml`.

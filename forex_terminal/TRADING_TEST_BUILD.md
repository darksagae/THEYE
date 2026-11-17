# Forex Terminal — Deriv trading test build

Linux x64 desktop build with **demo and real Deriv trading-account support**. It starts with automatic trading stopped and real trading unarmed. No account, balance, trade history, or credentials are bundled.

## Open and connect

1. Extract the entire archive, then run `./run-terminal.sh` from the extracted folder. Keep `data/` and `lib/` beside the executable. Requires a Linux x64 desktop with GTK 3 and libsecret; built and smoke-tested on Debian 13. This is not an Android APK or Windows program.
2. Complete the company setup. The local starter login is `manager` / `manager`; change it before regular use.
3. In **Account**, enter your registered **PAT application ID** and Personal Access Token privately in the app. Enable the Trade scope and the read access required by Deriv. Select **Current API (PAT)** and **Demo**. If multiple Options accounts match, enter the exact Options account ID. Start with a **demo trading account**, not a Wallet account. Tokens are stored in the OS secret service when available; otherwise the connection lasts for that session.
4. Check the account ID, currency, demo/live label and balance against Deriv. For PAT connections the explicit Demo/Real selection is checked against the account type reported by Deriv. The demo selection never falls back to a real account. The software does not transfer funds or convert demo money into real money.

The default connection method uses current Deriv PAT authentication: REST account discovery with Bearer and Deriv-App-ID headers, followed by a one-use OTP WebSocket session. Legacy WebSocket v3 authorization remains available only for older legacy API tokens. Do not send a PAT through the legacy login method. OAuth browser redirects are not implemented. A paid ChatGPT subscription does not supply broker credentials or trading funds.

## Automatic trading

Open **Automatic**, choose EUR/USD or GBP/USD, choose an entry rule and a stake, then press **Start automatic trading**. The app must remain open and connected. Opening the app or reconnecting does not resume automation.

The two entry rules are research hypotheses: EMA 5/20 cross aligned with EMA 200 direction, or Wilder RSI 14 recovery through 30/70 aligned with EMA 200. Both evaluate completed one-minute candles and send **five-minute fixed-payout Rise/Fall contracts**, where available for the account. These are not spot-FX orders with broker stop-losses. A correct signal is not a guaranteed profitable trade; the offered payout determines the break-even win rate.

Entries require fresh contiguous history, a fresh tick and a valid broker quote. One account position may be open at a time, at most 20 automatic entries are allowed per local day, and another stake must fit the remaining 2% daily loss budget. The desk's configured risk limits also apply. No martingale or loss-recovery stake increase is implemented. At the default 2% stake limit, a $10 account permits only $0.20; a higher broker minimum can mean no permissible trade.

**Stop** prevents new automatic entries. Contracts already sent remain at Deriv and can expire after stopping or closing the app. Keep the app open to reconcile their results. A lost buy response or a crash around submission pauses new entries instead of retrying a possibly accepted order. Check Deriv's statement and reconcile uncertain attempts before using the account again; there is no automatic uncertainty reset.

## Real-account controls

Real manual orders require arming under **Risk** and the configured practice gate. Automatic real orders additionally require typing `LIVE` for the displayed account and at least 200 broker-verified demo settlements, profitable overall, in that currency. Replay or seeded trades do not qualify. Passing this software gate does not establish that a strategy will remain profitable.

Orders, durable contract tracking, automatic state, and daily risk calculations are scoped to the broker account. Demo trades stay out of the accounting ledger. Real settlements post their net cash movement and costs atomically with the trade record. The dedicated test build uses a separate data folder and credential namespace from the ordinary app.

## What was verified

Static analysis, unit/regression tests with simulated Deriv REST/WebSocket services, a native Linux build and a clean UI launch. A real, unauthenticated current Deriv public WebSocket ping returned pong; it sent no order and does not verify private account authorization. Tests cover automatic demo and eligible real-mode order flows, concurrent position limits, stale data, duplicate candles, stopping, uncertain replies, offline expiries, process restart, migration, account isolation and transactional accounting.

**No authenticated Deriv demo or real transaction was performed during this build.** The user's credentials were unavailable. Product availability, actual broker execution, permissions, settlement timing and real-account reconciliation still require authenticated demo testing before considering live use. No profitable strategy or live readiness is claimed.

## Build from source

With Flutter 3.38.3 and Linux desktop dependencies installed:

```sh
cd forex_terminal
flutter pub get
flutter test
flutter analyze
flutter build linux --release --target lib/main_trading.dart
```

`lib/main_demo.dart` remains available as a separately guarded demo-only build. `lib/main_trading.dart` is the dual-mode test entry point. The bundle uses SQLite from the system; the provided launcher includes its native library. On this environment a local `pubspec.yaml` hook selects system SQLite because the native asset downloader cannot use its network proxy. That environment-only override is not a production dependency change.

Current Options accounts: https://developers.deriv.com/docs/options/get-accounts/

OTP WebSocket authentication: https://developers.deriv.com/docs/options/websocket/

Current authentication workflows: https://developers.deriv.com/docs/intro/authentication/

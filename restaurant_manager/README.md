# Restaurant Management

A THEYE till. Built on **`shared/theye_pos`** (company profile, sign-in, sidebar
shell, audit trail, double-entry books) and **`shared/theye_ui`** (the glass/liquid
theme and its widgets), so it looks and behaves like every other THEYE product.

Only what makes this a restaurant lives in this directory.

## What is here

```
restaurant_manager/
├── lib/
│   ├── main.dart                  wires TheyeStorage + Ledger, then routes
│   ├── db/restaurant_manager_database.dart
│   └── screens/                   one file per sidebar tab
├── linux/  windows/
└── test/
```

The eight tables every till has — `staff`, `shifts`, `drawer_reconciliations`,
`expenses`, `audit_log`, `accounts`, `journal_entries`, `journal_lines` — come
from `PosCoreSchema.create()`. So do the Books, Audit and Staff screens.

## Order Terminal and Kitchen

An order line **copies** the dish's name and price rather than referencing the
menu row. Editing the menu tomorrow must not rewrite what a customer was
charged today.

A ticket flips to `ready` on its own once every line is marked done, instead of
needing a second button pressed — that is exactly what gets forgotten during a
rush. An empty ticket cannot be sent to the kitchen, and a settled one refuses
both new lines and a second settlement.

The Kitchen screen is the one place this product departs from the till layout:
tickets as large cards in a grid, big type, one tap per line, read from a few
metres away by someone holding a pan. It still sits inside the shell, so a
single-screen kitchen works; a second monitor is a window-management change
rather than a rewrite.

## First run

The setup wizard asks for the company, contact details, currency and tax
registration, then hands over to sign-in. **Username `manager`, password
`manager`** — change it immediately from the Staff screen; anyone who can reach
the machine can sign in until you do.

Data lives in a deliberately visible folder — `%PUBLIC%\Theye\RestaurantManager` on Windows,
`~/Theye/RestaurantManager` elsewhere — so it can be found and backed up without being
talked through a hidden path.

## Build

```bash
export PATH="$HOME/flutter/bin:$PATH"   # Flutter 3.38.3, pinned in .metadata
flutter pub get
flutter analyze && flutter test
flutter build linux --release
export DISPLAY=:1 && flutter run -d linux
```

Windows builds run in `.github/workflows/build-windows.yml`.

## Money

Every payment posts a balanced double-entry journal in the same step that
records it, so the two can never drift apart. `Ledger.post()` throws rather
than writing an unbalanced entry, and writes nothing when it does. The Books
screen shows the trial balance; if debits and credits ever disagree there, the
database was edited outside the app.

Cash, mobile money and bank transfer each settle to their own account. A
transfer booked as cash would make the drawer reconciliation expect notes
nobody handed over.

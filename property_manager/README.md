# Property Management

A THEYE till. Built on **`shared/theye_pos`** (company profile, sign-in, sidebar
shell, audit trail, double-entry books) and **`shared/theye_ui`** (the glass/liquid
theme and its widgets), so it looks and behaves like every other THEYE product.

Only what makes this about buildings lives in this directory.

## What is here

```
property_manager/
├── lib/
│   ├── main.dart                  wires TheyeStorage + Ledger, then routes
│   ├── db/property_manager_database.dart
│   └── screens/                   one file per sidebar tab
├── linux/  windows/
└── test/
```

The eight tables every till has — `staff`, `shifts`, `drawer_reconciliations`,
`expenses`, `audit_log`, `accounts`, `journal_entries`, `journal_lines` — come
from `PosCoreSchema.create()`. So do the Books, Audit and Staff screens.

## Rent Desk

Rent charged follows the **lease**, not the unit. Raising a unit's advertised
rent must not silently rewrite what a sitting tenant already owes.

Raising a month's rent is idempotent: running the month-end twice does not
double what anyone owes. A unit can only have one live lease at a time — two
tenants on one unit is always a data-entry mistake, and it makes every arrears
figure for that unit meaningless.

Maintenance tickets sort urgent first and move open → in progress → done in one
tap, which is what a caretaker holding a phone actually needs.

## First run

The setup wizard asks for the company, contact details, currency and tax
registration, then hands over to sign-in. **Username `manager`, password
`manager`** — change it immediately from the Staff screen; anyone who can reach
the machine can sign in until you do.

Data lives in a deliberately visible folder — `%PUBLIC%\Theye\PropertyManager` on Windows,
`~/Theye/PropertyManager` elsewhere — so it can be found and backed up without being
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

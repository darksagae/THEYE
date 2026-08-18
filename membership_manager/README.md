# Membership Management

A THEYE till. Built on **`shared/theye_pos`** (company profile, sign-in, sidebar
shell, audit trail, double-entry books) and **`shared/theye_ui`** (the glass/liquid
theme and its widgets), so it looks and behaves like every other THEYE product.

Only what makes this about memberships lives in this directory.

## What is here

```
membership_manager/
├── lib/
│   ├── main.dart                  wires TheyeStorage + Ledger, then routes
│   ├── db/membership_manager_database.dart
│   └── screens/                   one file per sidebar tab
├── linux/  windows/
└── test/
```

The eight tables every till has — `staff`, `shifts`, `drawer_reconciliations`,
`expenses`, `audit_log`, `accounts`, `journal_entries`, `journal_lines` — come
from `PosCoreSchema.create()`. So do the Books, Audit and Staff screens.

## Front Desk

A subscription is a **dated window**, not a flag. "Is this person a member?" is
then a question about today's date, rather than about whether somebody
remembered to switch a boolean off when the money stopped.

Renewing early extends from the current expiry, so somebody who renews a week
ahead does not lose that week. Renewing after lapsing starts today — backdating
would sell them time they cannot use.

Check-ins record refusals as well as admissions. A member who keeps being
turned away is exactly who the front desk needs to see.

## First run

The setup wizard asks for the company, contact details, currency and tax
registration, then hands over to sign-in. **Username `manager`, password
`manager`** — change it immediately from the Staff screen; anyone who can reach
the machine can sign in until you do.

Data lives in a deliberately visible folder — `%PUBLIC%\Theye\MembershipManager` on Windows,
`~/Theye/MembershipManager` elsewhere — so it can be found and backed up without being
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

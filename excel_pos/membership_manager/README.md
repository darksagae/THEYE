# Membership Management — Excel companion

Reads and writes the **same `membership.db`** the Membership Management desktop app uses. Not an
export, not a copy: the same file, opened through `winsqlite3.dll`.

## Why it exists

Two things here are worth leaving the app for: importing a member register
somebody already keeps in a spreadsheet, and repricing the plans. Both are
bulk, both are painful one row at a time.

The ask this answers was *"an alternative data entry, and a backup in case
anything happens"* — not a second till.

## What it covers

| Sheet | What it does |
|---|---|
| **Members** | Bulk edit, and bulk admission. Member number, name, phone, joined, active. |
| **Plans** | Bulk edit. Name, price, length in days, active. |
| **Subscriptions** | Read-only, **ordered by expiry** — the sheet answers "who runs out next". |
| **Payments** | Read-only. What was taken, when, from whom. |

## How a sheet works

Press **Reload** to fill it. Edit any **yellow** cell. To add something, type
it onto the first empty row and **leave the ID blank** — a row with an ID is an
edit, a row without one is new. Press **Save**.

Three rules the engine keeps:

- **A half-typed row is skipped, not written.** A nameless record is harder to
  find later than a missing one.
- **A sheet with no yellow cells is read-only.** It is what the app recorded,
  and a second place that could rewrite it would be a second version of the
  truth.
- **A blank cell is not a zero.** A rent of 0 and a rent nobody has set are
  different facts.

## No money is taken here, deliberately

Selling a plan is not one insert. `sellPlan` reads the plan's length, finds any
unexpired subscription and **stacks the new one on top of it**, so a member who
renews early is not sold time they cannot use. Then it writes the subscription,
the payment, the journal entry and the audit line.

That rule decides when somebody's membership ends. Putting it in two places
means that one day they drift, and that day a member is turned away at the door
holding a receipt. So it stays in the app, and this workbook does the roll and
the plans.

## What it deliberately does not do

Selling a plan, taking a payment, checking a member in, and placing or lifting
a hold. All of those either compute a date or decide whether somebody gets
through the door.

## Setup — one time, ~3 minutes

1. Right-click `MembershipManager_Template.xlsx` → **Properties** → tick **Unblock** → OK.
   (Windows blocks macros in files that arrived from anywhere else. Skip this
   and the buttons do nothing, silently.)
2. **File → Options → Customize Ribbon** → tick **Developer**.
3. **Alt+F11** → **File → Import File…** and select every `.bas` in
   `modules/`. There are five.
4. Double-click **ThisWorkbook** in the Project pane and paste:
   ```vba
   Private Sub Workbook_Open()
       mod_App.WorkbookOpen
   End Sub
   ```
5. Double-click **mod_Setup**, click inside `CreateAllButtons`, press **F5**.
   That draws every button and wires it to its macro.
6. **File → Save As** → *Excel Macro-Enabled Workbook (\*.xlsm)*.
7. Reopen and click **Enable Content**.

Sign in with the same username and password as the desktop app. Run the app
once first, so the database and the company profile exist.

## How it connects

`winsqlite3.dll` — the SQLite engine already inside Windows 10 and 11. Nothing
to install, no ODBC driver, no Access.

The database is at

```
%PUBLIC%\Theye\MembershipManager\data\membership.db
```

which is a fixed, visible path by design: `theye_storage.dart` puts it there so
somebody who wants to back up or hand over their own data can find it without
being talked through a hidden folder. That decision is why `mod_Paths.bas` is
twenty lines of string building rather than a recursive search. If the folder
has been moved, type the full path on the **Settings** sheet.

## Files

```
MembershipManager_Template.xlsx    the workbook, generated
modules/
  mod_App.bas       sign-in, dashboard, the grid engine
  mod_Config.bas    everything specific to this product: all the SQL
  mod_SQLite.bas    winsqlite3.dll bindings
  mod_Paths.bas     finding the app's own files
  mod_Setup.bas     draws the buttons; run once
```

`mod_App.bas`, `mod_SQLite.bas` and `mod_Paths.bas` are **byte-identical**
across the four manager companions. Everything that differs is in
`mod_Config.bas`, which is where to look first when something is wrong.

Regenerate the workbook with:

```bash
python3 excel_pos/tools/build_manager_workbooks.py
```

## Known caveat: not yet run against real Excel

There is no Excel in the environment this was written in, so **none of this VBA
has executed.** It is written against the documented SQLite C API and standard
VBA interop patterns, and everything checkable without Excel is checked:

```bash
python3 excel_pos/tools/check_modules.py        # macros, sheets, placeholders
python3 excel_pos/tools/check_sql_against_db.py # every statement compiles
python3 excel_pos/tools/check_grid_shapes.py    # every grid's width agrees
```

Expect a debugging round on first run. Report the macro name and the exact
error text and it can be fixed from there.

## Concurrency

SQLite's file locking stops corruption if the app and this workbook are open at
the same time, but the workbook does not notice changes made in the app while a
sheet is on screen. Press **Reload** before editing anything you have not just
loaded.

Support: **support@7void.uk**

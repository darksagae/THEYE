# Property Management — Excel companion

Reads and writes the **same `property.db`** the Property Management desktop app uses. Not an
export, not a copy: the same file, opened through `winsqlite3.dll`.

## Why it exists

A landlord with thirty units wants a list, not a dialog per tenant. Loading
the rent book and marking off who has paid is the whole job, and it is a job a
grid does better than any screen. Pasting in a block of new units after buying
a building is the other one.

The ask this answers was *"an alternative data entry, and a backup in case
anything happens"* — not a second till.

## What it covers

| Sheet | What it does |
|---|---|
| **Rent** | Every active lease with what it has been charged, what has been paid and the balance — and the box that records a payment. |
| **Units** | Bulk edit. Property, unit label, rent. |
| **Tenants** | Bulk edit. Name and phone. |
| **Leases** | Bulk edit. Which unit, which tenant, the rent, the dates, and whether it is still running. |
| **Maintenance** | Bulk edit. The ticket list, its priority, status and cost. |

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

## Rent posts to the books

Recording a payment writes the same three things the app writes, in the same
order:

1. the `rent_payments` row,
2. a **balanced** journal entry — debit cash, mobile money or bank depending on
   the method, credit `4000` sales revenue,
3. the `audit_log` line.

As in `Ledger.post`, the entry is proved to balance **before** anything is
inserted and abandoned if it would not. An unbalanced set of books is worse
than a missing receipt.

## Why Charged and Paid are lifetime figures

`rent_payments` has no period column. A payment cannot be attributed to a
month, so filtering charges by month against unfiltered payments would produce
a balance that looks authoritative and is wrong. The selector filters by
**property** instead, which the data can actually answer.

## What it deliberately does not do

Raising charges, applying late-fee rules and closing a lease properly stay in
the app. Those touch `late_fee_rules` and the charge schedule, and a rule that
decides what somebody owes should live in one place.

## Setup — one time, ~3 minutes

1. Right-click `PropertyManager_Template.xlsx` → **Properties** → tick **Unblock** → OK.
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
%PUBLIC%\Theye\PropertyManager\data\property.db
```

which is a fixed, visible path by design: `theye_storage.dart` puts it there so
somebody who wants to back up or hand over their own data can find it without
being talked through a hidden folder. That decision is why `mod_Paths.bas` is
twenty lines of string building rather than a recursive search. If the folder
has been moved, type the full path on the **Settings** sheet.

## Files

```
PropertyManager_Template.xlsx    the workbook, generated
modules/
  mod_App.bas       sign-in, dashboard, the grid engine, and the rent desk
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

# Campus Management — Excel pilot

A working Excel front-end for `campus_manager`. It is **not an export**: it signs in
with the same credentials as the desktop app and reads and writes the same
`campus.db` — the same file, not a copy.

## Why it exists

A teacher with a class of forty-five and eight subjects wants a grid, not a
dialog per pupil. **Bulk mark entry is the one thing Excel is genuinely
better at than the app**, so that is what this is built around. Everything
else on the workbook is there because a person entering marks also needs to
see a balance and admit a late arrival without switching windows.

## What it covers

- **Marks** — a course register in a grid: pick the semester and the
  course, type the components, press Save. The total and grade are computed.
- **Progression** — every student's standing at a semester with the reason
  named: normal, carrying retakes, probation, or discontinued. Read-only.
- **Fees** — balances per student for a semester, and record a payment.
- **Students** — read, edit, and admit in bulk, with intake and study mode.
- **Dashboard** — the semester's totals and the last fourteen receipts.

## The mark grid

A mark per enrolment **per assessment component**, with the course total computed by weight.

Columns are read from `assessment_components`, so the split
the university set on the app's Regulations screen is the split this grid
shows — coursework 30–40%, examination at most 70%.

**The Total column is computed, never typed.** Save writes it back to
`enrolments.score` using the same weighted rule the app uses, so the
transcript and this sheet cannot disagree. A retake is flagged in its own
column, so nobody types last year's mark on this year's row.

Two rules are carried over from the app, because breaking either here would
quietly corrupt a report card:

- **A blank cell is not marked. It is not a zero.** Clearing a cell deletes
  the mark rather than storing 0 — the two facts are treated completely
  differently by an aggregate, a weighted total and a GPA alike.
- **A mark outside 0–100 is refused and named**, not silently clamped. The
  save reports the cell address and the student's name for each one.

## What it deliberately does not do

Result slips, transcripts, report cards and timetables stay in the app. They
are documents with layout rules, and the logic that builds them should live in
one place. This workbook is for the data going *in*.

## Setup — one time, ~3 minutes

1. **Unblock the file first**: right-click `CampusManager_Template.xlsx` → Properties →
   tick **Unblock** → OK. (Skipping this makes Excel open it read-only, which
   blocks the VBA import.)
2. File → Options → Customize Ribbon → tick **Developer**.
3. **Alt+F11** → File → Import File… → select **all six** `.bas` files in
   `modules/` (Ctrl+click to multi-select).
4. In the Project pane, double-click **ThisWorkbook** and paste:
   ```vb
   Private Sub Workbook_Open()
       mod_App.WorkbookOpen
   End Sub
   ```
5. Double-click **mod_Setup**, click inside `CreateAllButtons`, press **F5** —
   this draws and wires every button for you.
6. **File → Save As → "Excel Macro-Enabled Workbook (\*.xlsm)"**.
7. Close, reopen, click **Enable Content** on the yellow security bar.

## How it connects

| Need | Uses | Install required |
|---|---|---|
| Database | `winsqlite3.dll` — SQLite built into Windows 10/11 | none |
| Sign-in | the app's own `staff` table | none |
| Branding | the app's `company_profile.json` | none |

The database is at a **fixed, visible path** by design:

```
%PUBLIC%\Theye\CampusManager\data\campus.db
```

`TheyeStorage` puts it there rather than in AppData so that a head teacher who
wants to back up or hand over their own data can find it without being talked
through a hidden path. That one decision is why `mod_Paths` here is twenty
lines of string building, where the car-sales companion needs a recursive
search. If the folder has been moved, type the full path on the **Settings**
sheet.

## Fees post to the books

Recording a payment writes the same two things the app writes: the
`fee_payments` row **and** the balanced journal entry — debit cash, mobile
money or bank, credit revenue. As in `Ledger.post`, the entry is proved to
balance *before* anything is inserted and abandoned if it does not. An
unbalanced set of books is worse than a missing receipt.

## Files

| File | Purpose |
|---|---|
| `CampusManager_Template.xlsx` | The workbook — sheets, brand colours from `glass_liquid_theme.dart` |
| `modules/mod_SQLite.bas` | `winsqlite3.dll` wrapper. Byte-identical across every THEYE companion |
| `modules/mod_Paths.bas` | Finds the database and the company profile |
| `modules/mod_App.bas` | Sign-in, dashboard, fees, the roll. Byte-identical across the three school companions |
| `modules/mod_Config.bas` | **The product-specific SQL.** Everything that differs lives here |
| `modules/mod_Grid.bas` | The mark grid, and the Progression sheet |
| `modules/mod_Setup.bas` | Run once — creates and wires every button |

Regenerate the workbook with:

```bash
python3 excel_pos/tools/build_school_workbooks.py
```

## Known caveat: not yet run against real Excel

There is no Excel in the environment this was written in, so none of the VBA
has executed. What *could* be checked without it, was — and unlike the earlier
pilots, those checks are committed rather than done by hand:

```bash
python3 excel_pos/tools/check_modules.py          # macros, sheets, placeholders
python3 excel_pos/tools/check_sql_against_db.py   # every statement, real schema
```

The first proves every button's macro resolves to a real `Public Sub`, every
sheet the code names exists in the workbook, every SQL placeholder count
matches its parameter array, and every `XSql()`/`XParams()` pair agrees. The
second compiles **every statement against the database the app actually
creates**, which is what catches a column that is not called what the VBA
thinks it is.

Both pass. Expect a debugging round on first run anyway — report the macro
name and the exact error text and it can be fixed from there.

## Concurrency

SQLite's own file locking stops corruption if the app and this workbook are
open at once, but there is no protection beyond "last write wins" if the same
mark is edited in both simultaneously. Fine for a pilot; worth an API layer
before real multi-user use.

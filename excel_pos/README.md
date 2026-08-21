# Excel front-ends

Excel workbooks that read and write the **same SQLite database** the desktop
apps use. Not exports, not copies: the same file, opened through
`winsqlite3.dll` — the SQLite engine already inside Windows 10/11, so there is
nothing to install.

Each one signs in against the app's own `staff` table and reads its branding
from the app's `company_profile.json`, so a workbook carries the operator's
company name without anything being hardcoded.

| Pilot | Built around | Writes |
|---|---|---|
| [`car_sales_system/`](car_sales_system/) | Quotations, with the full URA tax breakdown as live formulas | quotations |
| [`agri_pos/`](agri_pos/) · [`pharma_pos/`](pharma_pos/) · [`supermarket_pos/`](supermarket_pos/) | Bulk catalogue editing | the product catalogue, and cash/mobile sales |
| [`produce_system/`](produce_system/) | Offloading and onloading ledgers | truck ledgers |
| [`school_manager/`](school_manager/) | **Bulk mark entry** — a class in a grid | marks, fees, the pupil roll |
| [`secondary_manager/`](secondary_manager/) | Marks per paper per component, and a class's Result 1/2 at a glance | marks, fees, the student roll |
| [`campus_manager/`](campus_manager/) | A course register by assessment component, and progression | component marks, fees, the student roll |

## Why the school ones exist

A teacher with a class of forty-five and eight subjects wants a grid, not a
dialog per pupil. **Bulk mark entry is the one thing Excel is genuinely better
at than the app.** Everything else on those workbooks is there because a
person entering marks also needs to see a balance and admit a late arrival
without switching windows.

What stays in the app, in all seven: result slips, transcripts, report cards
and timetables. They are documents with layout rules, and the logic that
builds them should live in one place.

## The rules the workbooks carry over

Three, and each of them would quietly corrupt a report card if broken:

- **A blank cell is not marked. It is not a zero.** Clearing a cell deletes
  the mark rather than storing 0. An aggregate over the best four subjects, a
  weighted O-level total and a credit-weighted GPA all treat those two facts
  completely differently.
- **A computed total is computed, never typed.** Campus writes the course
  total back to `enrolments.score` using the app's own weighted rule, so the
  transcript and the sheet cannot disagree.
- **A payment posts to the books.** The `fee_payments` row *and* the balanced
  journal entry, proved to balance before anything is inserted and abandoned
  if it does not — exactly as `Ledger.post` does.

## Tools

```bash
python3 excel_pos/tools/build_school_workbooks.py   # regenerate the 3 school .xlsx
python3 excel_pos/tools/check_modules.py            # static checks over all pilots
python3 excel_pos/tools/check_sql_against_db.py     # compile every statement
```

`check_modules.py` proves every button's macro resolves to a real `Public
Sub`, every sheet the code names exists in the workbook, every SQL
placeholder count matches its parameter array, and every `XSql()`/`XParams()`
pair agrees. It runs over all eight pilots.

`check_sql_against_db.py` compiles **every SQL statement against the database
the app actually creates**, using SQLite's `EXPLAIN` so nothing is written.
That is what catches a column which is not called what the VBA thinks it is —
and it did: it found a `misuse of aggregate function` in the campus CGPA
query that no amount of reading would have.

Both need the apps to have been run or seeded at least once.

## Known caveat

There is no Excel in the environment these were written in, so none of the
VBA has executed. It is written against the documented SQLite C API and
standard VBA interop patterns, and everything checkable without Excel is
checked by the two tools above. Expect a debugging round on first run —
report the macro name and the exact error text and it can be fixed from
there.

## Concurrency

SQLite's file locking stops corruption if an app and its workbook are open at
once, but there is no protection beyond "last write wins" if the same record
is edited in both simultaneously. Fine for a pilot; worth an API layer before
real multi-user use.

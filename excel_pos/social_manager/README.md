# Social Manager — Excel companion

Reads and writes the **same `social.db`** the Social Manager desktop app uses. Not an
export, not a copy: the same file, opened through `winsqlite3.dll`.

## Why it exists

Writing twenty captions and setting twenty times is a grid's job. Doing it in
a dialog per post is not.

The ask this answers was *"an alternative data entry, and a backup in case
anything happens"* — not a second till.

## What it covers

| Sheet | What it does |
|---|---|
| **Schedule** | **One row per target.** Edit the caption, the time and the status. |
| **Posts** | Bulk edit, and new posts. Title, body, status. |
| **Channels** | Read-only, and see below. |
| **Media** | Read-only. Every file the app knows about. |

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

## One row per target, not per post

A post going to four channels is four rows. A caption, a time and a status all
belong to the **target** rather than the post: the same words go out to
Instagram at nine and to Facebook at noon, and one of them can fail while the
others do not. A row per post could not say that.

New rows are not accepted on the Schedule — creating a target means pairing a
post with a channel, and post titles are neither unique nor required. Getting
that wrong would silently schedule the right words at the wrong account. Aim a
post at a channel in the app; adjust the caption and the timing here.

Three columns are never written from this sheet even though they are on the
targets table: `idempotency_key`, `external_post_id` and `attempts`. They
belong to the worker, and overwriting an idempotency key is how the same
photograph gets posted twice.

## Channels is read-only, and must stay that way

That table holds the OAuth account linkage — `external_id`, `worker_ref`,
`token_state`, the expiry. It is written by the connect flow and by the worker.
A workbook that could write it would be a workbook that could quietly point an
account somewhere else.

The token, the worker reference and the external id are **not shown at all**,
not because they would not fit but because a credential that is never put on a
sheet cannot be copied off one.

## No money anywhere

This product calls `Ledger.configure` so the shared Settings, Staff and Audit
screens have a ledger to talk to, but it never calls `Ledger.post` — it takes
no money at all. So there is no desk and no Books sheet, and the dashboard
counts posts rather than shillings.

## What it deliberately does not do

Connecting an account, uploading media, and sending anything. Publishing goes
through the worker, which owns retries, rate limits and per-platform rules.

## Setup — one time, ~3 minutes

1. Right-click `SocialManager_Template.xlsx` → **Properties** → tick **Unblock** → OK.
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
%PUBLIC%\Theye\SocialManager\data\social.db
```

which is a fixed, visible path by design: `theye_storage.dart` puts it there so
somebody who wants to back up or hand over their own data can find it without
being talked through a hidden folder. That decision is why `mod_Paths.bas` is
twenty lines of string building rather than a recursive search. If the folder
has been moved, type the full path on the **Settings** sheet.

## Files

```
SocialManager_Template.xlsx    the workbook, generated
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

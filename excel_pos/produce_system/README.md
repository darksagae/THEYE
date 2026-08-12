# Produce System — Excel pilot

A real, working Excel front-end for `produce_system`, built to prove out
whether a full "Excel POS" is viable before committing to it for all five
THEYE products (see the discussion this came out of). It is **not a mockup**
— it reads and writes the exact same `produce_system.db` SQLite database
and `company/produce_profile.json` branding file the Flutter app itself
uses, so changes made in one show up in the other.

## What's covered (pilot scope)

- Login (checks the same `accounts` table)
- Starting a new offloading/onloading truck
- Entering bag weights, with live totals (bags, total kg, payable to
  seller, workers' pay — same tiered-rate rule as the app)
- Registering a truck
- History of registered trucks
- Branding: company name + logo pulled live from the same profile file
  the app's setup wizard writes

**Not yet covered:** the Settings screen, PDF sheet printing/export, the
setup wizard itself (a produce_system install still needs to be run once
to create the database and company profile — this workbook doesn't
create a company from scratch). Reasonable next slice once this pilot is
confirmed working.

## How it connects to the database

Uses `winsqlite3.dll` — the SQLite engine already built into Windows
10/11 (Microsoft ships it for UWP apps). This means **no ODBC driver
install, no bundled DLL, nothing to configure** — `modules/mod_SQLite.bas`
calls it directly.

`mod_App.FindDatabasePath()` looks for `produce_system.db` in the same
folder Flutter's `path_provider` package would put it on Windows
(`%LOCALAPPDATA%\produce_system\`, with a couple of fallback locations
tried too). If it can't find it automatically, type the full path
directly into `Dashboard!B2`.

## Setup (one-time, per machine)

1. **Enable the Developer tab**: File → Options → Customize Ribbon →
   check "Developer".
2. **Alt+F11** to open the VBA editor. **File → Import File…** and import
   all four `.bas` files from `modules/`:
   `mod_SQLite.bas`, `mod_Branding.bas`, `mod_App.bas`, `mod_Setup.bas`.
3. **Wire up `Workbook_Open`**: in the VBA editor's Project pane,
   double-click **ThisWorkbook** and paste:
   ```vb
   Private Sub Workbook_Open()
       mod_App.WorkbookOpen
   End Sub
   ```
4. **Create the buttons automatically.** In the VBA editor's Project pane,
   double-click **mod_Setup**, click anywhere inside the `CreateAllButtons`
   sub, and press **F5** (Run → Run Sub). This creates and wires up all 9
   buttons across Login/Dashboard/TruckEntry/History in one shot — no
   manual "Insert Button, draw, assign macro" needed. Safe to re-run if
   something looks off; it removes its own previous buttons first.
5. **Save As → "Excel Macro-Enabled Workbook (*.xlsm)"**.
6. On next open, Excel will show a security warning bar — click **"Enable
   Content"** (macros are required for this workbook to do anything).

## Files here

- `ProduceSystem_Template.xlsx` — the workbook: sheet layout, brand
  colors (pulled from `produce_system/lib/theme/glass_liquid_theme.dart`),
  and the totals formulas on TruckEntry. Import the VBA modules into this
  and Save As `.xlsm` per the steps above.
- `modules/mod_SQLite.bas` — low-level `winsqlite3.dll` wrapper (open,
  query, exec, bind parameters).
- `modules/mod_Branding.bas` — brand colors + reads the company profile
  JSON and logo.
- `modules/mod_App.bas` — the actual app logic: login, dashboard, truck
  entry, history, wired to the sheets above.
- `modules/mod_Setup.bas` — run once (`CreateAllButtons`, F5) to create
  and wire up every button automatically instead of doing it by hand.

## Known caveat: this is untested

There is no Excel available in the environment that wrote this code, so
none of it has actually been run. It's written from the documented
SQLite C API and established VBA/WinAPI interop patterns (the `*16`
UTF-16 SQLite functions, `winsqlite3.dll`, `PtrSafe`/`LongPtr` for 64-bit
Office), but **expect a debugging round with real error messages** the
first time you run it through — the same back-and-forth this repo's
Codespaces/Flutter setup went through before it worked. Report exactly
what breaks (the macro name, the error text) and it'll get fixed from
there.

## Concurrency note

If someone is using the Excel workbook and the Flutter app against the
same database file at the same time, SQLite's own file locking prevents
corruption, but there's no protection against two people editing the
*same* truck at once beyond "last write wins." Fine for a pilot with one
user at a time; worth designing around properly (e.g. an API layer
instead of direct file access) before this goes to real multi-user use.

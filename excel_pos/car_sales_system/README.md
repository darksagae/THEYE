# Car Sales System — Excel pilot

A working Excel front-end for `car_sales_system`. It is **not a mockup**: it
signs in with the same credentials as the desktop app, reads and writes the
same `sales_system.db`, and saves quotations with `invoiceType = 'quotation'`
so the desktop app lists them alongside its own.

The layout follows the client's own `QUOTATION_TAX_VALUATIONS` workbook
(First / Second Installment, per-category tax sheets) — but generically, with
no company's name or branding baked in. Company name, tagline and bank details
are read live from whatever the desktop app's setup wizard wrote.

## What it covers

- **Sign in** against the same accounts as the app
- **New quotation** — customer, vehicle, First Installment (C&F Mombasa →
  Clearance → C&F Kampala → TT charges, USD × rate → UGX), Second Installment
  (URA taxes, number plates, insurance, agent fees), Grand Total
- **Full URA tax breakdown** on its own sheet, live-calculating from vehicle
  class / year / CIF / exchange rate
- **Saved quotations list**, and reopening one to edit and re-save
- **Branding** — company name, tagline and bank block pulled from the app's
  own `company_profile.json`

Not covered: payments, demand letters, PDF export, the setup wizard. Run the
desktop app first so the database and company profile exist.

## Tax rates — one table, matching the app

The `TaxBreakdown` sheet drives everything off a rate table (columns H–N),
one row per vehicle class, mirroring the four categories in the source
workbook and the corrected logic in `invoice_form_screen.dart`:

| Class | Duty | IDF | Infra | Env levy | Reg fee |
|---|---|---|---|---|---|
| Car | 25% | 1% | 1.5% | 50%, only if 10+ yrs old | 1,500,000 |
| Trucks & Cabins | 25% | — | 1.5% | 20% flat | 1,500,000 |
| 7 Tonne Trucks | 10% | — | 1.5% | 20% flat | 1,250,000 |
| Tractor Heads and 20> | — | — | — | 20% flat | 1,250,000 |

Plus VAT 18% on (CV + duty), WHT 6% of CV, stamp duty 18,000 and
registration form 35,000 on every class.

Two things worth knowing, because they were bugs in the app until recently:
the Import Declaration Fee exists **only** on the car sheets, and the
environmental levy is **year-gated for cars only** — every truck class pays it
flat regardless of age.

Because these are Excel formulas rather than VBA, you can click any cell and
see exactly how a number was reached — and `Save quotation` writes back the
value the sheet is showing, so what's stored always matches what was on screen.

## Setup — one time, ~3 minutes

1. **Unblock the file first**: right-click `CarSales_Template.xlsx` →
   Properties → tick **Unblock** → OK. (Skipping this makes Excel open it
   read-only, which blocks the VBA import.)
2. File → Options → Customize Ribbon → tick **Developer**.
3. **Alt+F11** → File → Import File… → select **all five** `.bas` files in
   `modules/` (Ctrl+click to multi-select):
   `mod_SQLite`, `mod_Crypto`, `mod_Paths`, `mod_App`, `mod_Setup`.
4. In the Project pane, double-click **ThisWorkbook** and paste:
   ```vb
   Private Sub Workbook_Open()
       mod_App.WorkbookOpen
   End Sub
   ```
5. Double-click **mod_Setup**, click inside `CreateAllButtons`, press **F5** —
   this draws and wires all 12 buttons for you.
6. **File → Save As → "Excel Macro-Enabled Workbook (\*.xlsm)"**.
7. Close, reopen, click **Enable Content** on the yellow security bar.

## How it connects

| Need | Uses | Install required |
|---|---|---|
| Database | `winsqlite3.dll` — SQLite built into Windows 10/11 | none |
| Password check | `bcrypt.dll` — SHA-256, matching `AuthService._hash` | none |
| Branding / credentials | reads the app's own JSON files | none |

`mod_Paths` finds all three automatically (`sales_system.db` lives at
`%LOCALAPPDATA%\THEYE_Car_Sales_System\`; the two JSON files sit under
Flutter's app-support folder, whose exact name depends on the built exe, so
they're located by a depth-limited search). Anything it can't find can be
typed onto the **Settings** sheet, which also shows what it did resolve.

## Files

| File | Purpose |
|---|---|
| `CarSales_Template.xlsx` | The workbook — six sheets, brand colours from `glass_liquid_theme.dart`, all quotation/tax formulas |
| `modules/mod_SQLite.bas` | `winsqlite3.dll` wrapper (open / query / exec / bind) |
| `modules/mod_Crypto.bas` | SHA-256 via `bcrypt.dll` |
| `modules/mod_Paths.bas` | Locates the database and the app's JSON files |
| `modules/mod_App.bas` | Sign-in, dashboard, quotation create/save/reopen |
| `modules/mod_Setup.bas` | Run once — creates and wires every button |

## Known caveat: not yet run against real Excel

There's no Excel in the environment this was written in, so none of the VBA
has actually executed. It's written against the documented SQLite C API,
Windows' CNG (`BCryptHash`) and standard VBA interop patterns, and the parts
that *can* be checked without Excel were: every button's macro resolves to a
real `Public Sub`, every SQL statement's placeholder count matches its
parameter count, and the `INSERT` column count matches its values list.

Expect a debugging round on first run — same as the Codespaces/Flutter setup
in this repo went through. Report the macro name and the exact error text and
it can be fixed from there.

## Concurrency

SQLite's own file locking stops corruption if the app and this workbook are
open at once, but there's no protection beyond "last write wins" if the same
quotation is edited in both simultaneously. Fine for a pilot; worth an API
layer before real multi-user use.

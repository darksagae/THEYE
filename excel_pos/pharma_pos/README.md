# Pharma POS — Excel companion

Reads and writes the same `pharma_pos.db` the desktop app uses. Not a mockup and not
a copy: sign-in checks the app's own `staff` table, and every figure comes
straight out of that database.

## What it does

**Reads** — dashboard (today's sales count/total, expenses, net, low-stock
and expiring-soon counts), recent sales, inventory, expenses, and a trial
balance straight from `journal_lines`.

**Writes** — the product catalogue only: name, category, prices, low-stock
threshold, expiry, barcode, tag, batch, supplier and reorder qty. Bulk-edit hundreds of rows and
press **Save changes**, which is the thing Excel is genuinely better at than
a POS form.

Batch no, Supplier and Reorder qty are included, matching this product's extra `products` columns.

## What it deliberately does not do

It does not record sales, stock receipts or expenses.

Each of those posts balanced double-entry journal lines through the app's
`Ledger` service. A single sale writes six: the channel account (or a
cash/receivable split for a loan sale), sales revenue net of VAT, VAT
payable, cost of sales, and inventory. `Ledger.post` rejects an unbalanced
entry outright.

Re-implementing that VAT split, the loan handling and the account codes in
VBA would mean the same rules living in two places, and any drift would
quietly corrupt the books — a wrong trial balance is worse than a missing
feature. So those actions stay in the app, where the posting logic lives
once.

That is also why **stock is read-only** here: stock moves through sales and
stock receipts, and both post to the books.

## Setup — one time

1. Right-click the `.xlsx` → Properties → tick **Unblock** → OK. (Skipping
   this makes Excel open it read-only, which blocks the VBA import.)
2. File → Options → Customize Ribbon → tick **Developer**.
3. **Alt+F11** → File → Import File… → select all four `.bas` files in
   `modules/` (Ctrl+click): `mod_SQLite`, `mod_Config`, `mod_App`,
   `mod_Setup`.
4. Double-click **ThisWorkbook** in the Project pane, paste:
   ```vb
   Private Sub Workbook_Open()
       mod_App.WorkbookOpen
   End Sub
   ```
5. Double-click **mod_Setup**, click inside `CreateAllButtons`, press **F5**.
6. **File → Save As → "Excel Macro-Enabled Workbook (*.xlsm)"**.
7. Reopen, click **Enable Content**.

Sign in with the same username/password as the app. Run the app's setup
wizard first so the database and company profile exist.

## How it connects

`winsqlite3.dll` — the SQLite engine already inside Windows 10/11. No
driver, no bundled DLL. The database is located automatically under the
app-support folder; if that fails, type the path on the **Settings** sheet.

## Files

| File | Purpose |
|---|---|
| `PharmaPOS_Template.xlsx` | The workbook — ReadMe, Login, Dashboard, Inventory, Expenses, Books, Settings |
| `modules/mod_SQLite.bas` | `winsqlite3.dll` wrapper |
| `modules/mod_Config.bas` | **The only product-specific module** — database name and the inventory column mapping |
| `modules/mod_App.bas` | Sign-in, dashboard, inventory read/write, expenses, trial balance |
| `modules/mod_Setup.bas` | Run once; creates and wires every button |

`mod_App`, `mod_SQLite` and `mod_Setup` are byte-identical across the three
POS products — only `mod_Config` differs.

## Not yet run against real Excel

There is no Excel in the environment this was written in, so the VBA has not
executed. What could be checked without it was: the inventory columns in
`mod_Config` match both the sheet's header row and the real `products`
schema, the editable-column indices line up with their `UPDATE` clause, and
every button macro resolves to a real `Public Sub`. Expect a debugging round
on first run — report the macro name and exact error text.

## Concurrency

SQLite's file locking prevents corruption when the app and this workbook are
open together, but there is no protection beyond last-write-wins if the same
product row is edited in both at once.

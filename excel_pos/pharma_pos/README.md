# Pharma POS — Excel companion

Reads and writes the same `pharma_pos.db` the desktop app uses. Not a mockup and not
a copy: sign-in checks the app's own `staff` table, and every figure comes
straight out of that database.

## What it does

**Reads** — dashboard (today's sales count/total, expenses, net, low-stock
and expiring-soon counts), recent sales, inventory, expenses, and a trial
balance straight from `journal_lines`.

**Sells** — the **Sale** sheet is a working till for **cash and mobile**
sales. Type a barcode or product name, set quantities, press *Complete sale*.
It writes the same seven things the app writes: the `sales` row, a
`sale_items` row per line, the stock decrement, a `stock_moves` 'out' move
per line, an `audit_log` entry, and the balanced `journal_entries` +
`journal_lines` — the same legs as `Ledger.postSale` (channel account debit,
sales revenue net of VAT, VAT payable, cost of sales, inventory), with VAT
extracted from the inclusive total exactly as `Ledger._vatOf` does. As in
`Ledger.post`, the entry is proved to balance **before** anything is
written, and the sale is refused rather than half-recorded if it does not.

**Writes** — the product catalogue: name, category, prices, low-stock
threshold, expiry, barcode, tag, batch, supplier and reorder qty. Bulk-edit hundreds of rows and
press **Save changes**, which is the thing Excel is genuinely better at than
a POS form.

Batch no, Supplier and Reorder qty are included, matching this product's extra `products` columns.

## What stays in the app

**Loan sales**, **stock receipts** and **expenses**.

A loan sale additionally opens a debtor record with a customer, contact and
pledged date, and splits the debit between cash and receivables. Stock
receipts and expenses post their own journal entries. Each is a second set
of rules that would then live in two places, so they are left where the
posting logic lives once. Choosing `loan` on the Sale sheet is refused with
an explanation rather than written incorrectly.

**Stock is read-only in the Inventory sheet** for the same reason: it moves
through sales (handled here, with the posting) and stock receipts (not).

## Setup — one time

1. Right-click the `.xlsx` → Properties → tick **Unblock** → OK. (Skipping
   this makes Excel open it read-only, which blocks the VBA import.)
2. File → Options → Customize Ribbon → tick **Developer**.
3. **Alt+F11** → File → Import File… → select all five `.bas` files in
   `modules/` (Ctrl+click): `mod_SQLite`, `mod_Config`, `mod_App`,
   `mod_Sale`, `mod_Setup`.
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
| `modules/mod_Sale.bas` | The till: cart, totals, and the full sale write including the journal posting |
| `modules/mod_Setup.bas` | Run once; creates and wires every button |

`mod_App`, `mod_SQLite` and `mod_Setup` are byte-identical across the three
POS products — only `mod_Config` differs.

## Not yet run against real Excel

There is no Excel in the environment this was written in, so the VBA has not
executed. What could be checked without it was: the inventory columns in
`mod_Config` match both the sheet's header row and the real `products`
schema, the editable-column indices line up with their `UPDATE` clause, and
every button macro resolves to a real `Public Sub`, every table and column
`mod_Sale` writes exists in this product's schema, and its six account codes
match `Ledger`'s constants. Expect a debugging round on first run — report
the macro name and exact error text.

Worth doing on first use: record one small cash sale here, then open the
app's Books screen and confirm the trial balance still balances.

## Concurrency

SQLite's file locking prevents corruption when the app and this workbook are
open together, but there is no protection beyond last-write-wins if the same
product row is edited in both at once.

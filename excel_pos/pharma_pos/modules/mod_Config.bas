Attribute VB_Name = "mod_Config"
Option Explicit

' ============================================================================
' The only product-specific file. mod_App, mod_SQLite and mod_Setup are
' byte-identical across agri_pos, pharma_pos and supermarket_pos.
'
' The inventory column indices below MUST match the Inventory sheet column
' order in this workbook. Both are generated from one spec, so change the
' generator rather than editing either by hand.
' ============================================================================

Public Const APP_TITLE As String = "Pharma POS"
Public Const DB_FILE As String = "pharma_pos.db"

' Columns the Inventory sheet shows, in sheet order.
Public Function InventorySelect() As String
    InventorySelect = "id, name, category, buying_cost, limit_price, retail_price, stock_count, low_stock_threshold, expiry_date, barcode, tag, batch_no, supplier, reorder_qty"
End Function

Public Function InventoryColumnCount() As Long
    InventoryColumnCount = 14
End Function

' The editable subset as a SET clause. Order matches
' InventoryUpdateColumns() so bound parameters line up.
Public Function InventoryUpdateSet() As String
    InventoryUpdateSet = "name = ?, category = ?, buying_cost = ?, limit_price = ?, retail_price = ?, low_stock_threshold = ?, expiry_date = ?, barcode = ?, tag = ?, batch_no = ?, supplier = ?, reorder_qty = ?"
End Function

' 1-based sheet column indices feeding InventoryUpdateSet(), same order.
' The caller binds the row id last.
Public Function InventoryUpdateColumns() As Variant
    InventoryUpdateColumns = Array(2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14)
End Function

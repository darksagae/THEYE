Attribute VB_Name = "mod_Config"
Option Explicit

' ============================================================================
' Everything specific to Restaurant Management. mod_App, mod_SQLite and
' mod_Paths are byte-identical across the four manager companions; this file
' is where they differ.
'
' NO MONEY DESK HERE, and that is a decision rather than an omission. A
' ticket is being settled at a live till in the next room, and `payOrder`
' carries real rules while it does: it refuses an overpayment outright rather
' than crediting sales with money the customer did not spend on food, it
' handles a part-settlement, it closes the order only when what is left is
' under the settlement epsilon. Two places that can take the same table's
' money is how a table gets charged twice.
'
' What Excel is genuinely better at here is the MENU. Repricing forty dishes
' before a Monday, or turning a section off because the supplier did not
' come, is painful item by item in an app and trivial in a grid. That is what
' this workbook is for; the tickets are here to be read, not edited.
'
' `order_items` copies `name` and `unit_price` from the menu on purpose, so a
' later menu edit cannot rewrite history. The Lines sheet shows the copies —
' which is why an old ticket can disagree with today's menu and be right.
' ============================================================================

Public Const APP_TITLE As String = "Restaurant Management"
Public Const PRODUCT_FOLDER As String = "RestaurantManager"
Public Const DB_FILE As String = "restaurant.db"
Public Const RECEIPT_PREFIX As String = "T"
Public Const ENTRY_TYPE As String = "sale"
Public Const ENTRY_MEMO As String = "Restaurant order"

' ---------------------------------------------------------------- dashboard

Public Function DashboardSql() As String
    DashboardSql = _
        "SELECT " & _
        " (SELECT COUNT(*) FROM menu_items WHERE available = 1)," & _
        " (SELECT COUNT(*) FROM tables_)," & _
        " (SELECT COUNT(*) FROM orders WHERE status NOT IN ('paid', 'void'))," & _
        " (SELECT COALESCE(SUM(amount), 0) FROM order_payments" & _
        "    WHERE substr(at, 1, 10) = date('now'))," & _
        " (SELECT COUNT(*) FROM orders" & _
        "    WHERE substr(opened_at, 1, 10) = date('now'))," & _
        " (SELECT COUNT(*) FROM order_items WHERE state <> 'done')"
End Function

Public Function RecentColumnCount() As Long
    RecentColumnCount = 6
End Function

Public Function RecentSql() As String
    RecentSql = _
        "SELECT o.ticket_no, substr(op.at, 1, 16)," & _
        "       COALESCE(t.label, o.kind), op.amount, op.method, o.operator" & _
        "  FROM order_payments op" & _
        "  JOIN orders o ON o.id = op.order_id" & _
        "  LEFT JOIN tables_ t ON t.id = o.table_id" & _
        " ORDER BY op.id DESC LIMIT 14"
End Function

' --------------------------------------------------------------- the desk

Public Function HasDesk() As Boolean
    HasDesk = False
End Function

Public Function DeskSheet() As String
    DeskSheet = ""
End Function

Public Function DeskRefLabel() As String
    DeskRefLabel = ""
End Function

Public Function DeskColumnCount() As Long
    DeskColumnCount = 0
End Function

Public Function DeskRowsSql() As String
    DeskRowsSql = ""
End Function

Public Function DeskRowsParams(ByVal scope As String) As Variant
    DeskRowsParams = Array()
End Function

Public Function DeskLookupSql() As String
    DeskLookupSql = ""
End Function

Public Function PaymentInsertSql() As String
    PaymentInsertSql = ""
End Function

Public Function PaymentInsertParams(ByVal subjectId As Long, ByVal receipt As String, _
                                    ByVal amount As Double, ByVal method As String, _
                                    ByVal operator As String) As Variant
    PaymentInsertParams = Array()
End Function

Public Function ReceiptCountSql() As String
    ReceiptCountSql = ""
End Function

' -------------------------------------------------------------- the grids

Public Function GridCount() As Long
    GridCount = 4
End Function

Public Function GridSheet(ByVal i As Long) As String
    Select Case i
        Case 1: GridSheet = "Menu"
        Case 2: GridSheet = "Tables"
        Case 3: GridSheet = "Tickets"
        Case 4: GridSheet = "Lines"
    End Select
End Function

Public Function GridColumns(ByVal i As Long) As Long
    Select Case i
        Case 1: GridColumns = 5
        Case 2: GridColumns = 3
        Case 3: GridColumns = 9
        Case 4: GridColumns = 8
    End Select
End Function

Public Function GridRequired(ByVal i As Long) As Variant
    Select Case i
        Case 1: GridRequired = Array(2, 4)
        Case 2: GridRequired = Array(2)
        Case 3: GridRequired = Array(2)
        Case 4: GridRequired = Array(2)
    End Select
End Function

Public Function GridSelect(ByVal i As Long) As String
    Select Case i
        Case 1: GridSelect = MenuSql()
        Case 2: GridSelect = TablesSql()
        Case 3: GridSelect = TicketsSql()
        Case 4: GridSelect = LinesSql()
    End Select
End Function

Public Function GridSelectParams(ByVal i As Long) As Variant
    GridSelectParams = Array()
End Function

''' Tickets and Lines have no insert or update. An order is a thing that
''' happened at a till, with a status machine behind it; editing one here
''' would be editing history.
Public Function GridInsert(ByVal i As Long) As String
    Select Case i
        Case 1: GridInsert = MenuAddSql()
        Case 2: GridInsert = TableAddSql()
    End Select
End Function

Public Function GridInsertParams(ByVal i As Long, ByVal ws As Worksheet, _
                                 ByVal r As Long) As Variant
    Select Case i
        Case 1: GridInsertParams = MenuAddParams(ws, r)
        Case 2: GridInsertParams = TableAddParams(ws, r)
        Case Else: GridInsertParams = Array()
    End Select
End Function

Public Function GridUpdate(ByVal i As Long) As String
    Select Case i
        Case 1: GridUpdate = MenuSaveSql()
        Case 2: GridUpdate = TableSaveSql()
    End Select
End Function

Public Function GridUpdateParams(ByVal i As Long, ByVal ws As Worksheet, _
                                 ByVal r As Long) As Variant
    Select Case i
        Case 1: GridUpdateParams = MenuSaveParams(ws, r)
        Case 2: GridUpdateParams = TableSaveParams(ws, r)
        Case Else: GridUpdateParams = Array()
    End Select
End Function

Public Sub FillGridSelectors(ByVal i As Long)
    ' Nothing to fill: neither editable grid names a row in another table.
End Sub

' ------------------------------------------------------------------- menu

Public Function MenuSql() As String
    MenuSql = _
        "SELECT id, name, category, price, available" & _
        "  FROM menu_items ORDER BY category, name"
End Function

Public Function MenuAddSql() As String
    MenuAddSql = _
        "INSERT INTO menu_items (name, category, price, available)" & _
        " VALUES (?, ?, ?, ?)"
End Function

Public Function MenuAddParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    MenuAddParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        Category(ws.Cells(r, 3).Value), _
        mod_App.Num(ws.Cells(r, 4).Value), _
        Flag(ws.Cells(r, 5).Value))
End Function

Public Function MenuSaveSql() As String
    MenuSaveSql = _
        "UPDATE menu_items SET name = ?, category = ?, price = ?," & _
        " available = ? WHERE id = ?"
End Function

Public Function MenuSaveParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    MenuSaveParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        Category(ws.Cells(r, 3).Value), _
        mod_App.Num(ws.Cells(r, 4).Value), _
        Flag(ws.Cells(r, 5).Value), _
        CLng(mod_App.Num(ws.Cells(r, 1).Value)))
End Function

''' The column defaults to 'general' in the schema, and a blank cell should
''' mean the default rather than an empty category that sorts on its own
''' above everything else.
Private Function Category(ByVal v As Variant) As String
    If mod_App.IsBlank(v) Then
        Category = "general"
    Else
        Category = Trim$(CStr(v))
    End If
End Function

' ----------------------------------------------------------------- tables

Public Function TablesSql() As String
    TablesSql = "SELECT id, label, seats FROM tables_ ORDER BY label"
End Function

Public Function TableAddSql() As String
    TableAddSql = "INSERT INTO tables_ (label, seats) VALUES (?, ?)"
End Function

Public Function TableAddParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    TableAddParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        Seats(ws.Cells(r, 3).Value))
End Function

Public Function TableSaveSql() As String
    TableSaveSql = "UPDATE tables_ SET label = ?, seats = ? WHERE id = ?"
End Function

Public Function TableSaveParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    TableSaveParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        Seats(ws.Cells(r, 3).Value), _
        CLng(mod_App.Num(ws.Cells(r, 1).Value)))
End Function

''' The schema's own default. A table with zero seats is not a table.
Private Function Seats(ByVal v As Variant) As Long
    Dim n As Long
    n = CLng(mod_App.Num(v))
    If n < 1 Then n = 2
    Seats = n
End Function

' -------------------------------------------------------- tickets (read)

Public Function TicketsSql() As String
    TicketsSql = _
        "SELECT o.id, o.ticket_no, COALESCE(t.label, ''), o.kind, o.status," & _
        "       substr(o.opened_at, 1, 16), o.operator," & _
        " (SELECT COALESCE(SUM(oi.unit_price * oi.quantity), 0)" & _
        "    FROM order_items oi WHERE oi.order_id = o.id)," & _
        " (SELECT COALESCE(SUM(op.amount), 0)" & _
        "    FROM order_payments op WHERE op.order_id = o.id)" & _
        "  FROM orders o LEFT JOIN tables_ t ON t.id = o.table_id" & _
        " ORDER BY o.id DESC"
End Function

' ---------------------------------------------------------- lines (read)

''' `name` and `unit_price` come from order_items, not menu_items: they were
''' copied when the line was rung up precisely so a later repricing cannot
''' change what a served table was charged.
Public Function LinesSql() As String
    LinesSql = _
        "SELECT oi.id, o.ticket_no, oi.name, oi.unit_price, oi.quantity," & _
        "       oi.unit_price * oi.quantity, oi.state, oi.note" & _
        "  FROM order_items oi JOIN orders o ON o.id = oi.order_id" & _
        " ORDER BY oi.order_id DESC, oi.id"
End Function

' ---------------------------------------------------------------- helpers

''' 1 unless somebody clearly meant otherwise. A blank Available column on a
''' pasted-in menu means the dish is on, not off.
Public Function Flag(ByVal v As Variant) As Long
    If mod_App.IsBlank(v) Then Flag = 1: Exit Function
    Select Case LCase$(Trim$(CStr(v)))
        Case "0", "no", "n", "false", "off", "unavailable": Flag = 0
        Case Else: Flag = 1
    End Select
End Function

Attribute VB_Name = "mod_Config"
Option Explicit

' ============================================================================
' Everything specific to Membership Management. mod_App, mod_SQLite and
' mod_Paths are byte-identical across the four manager companions; this file
' is where they differ.
'
' NO MONEY DESK HERE, and that is a decision rather than an omission. Selling
' a plan is not one insert: `sellPlan` reads the plan's length, finds any
' unexpired subscription and stacks the new one on top of it so a member who
' renews early is not sold time they cannot use, then writes the
' subscription, the payment, the journal entry and the audit line. That rule
' decides when somebody's membership ends. Reproducing it here would put the
' same rule in two places, and the day they drift is the day a member is
' turned away at the door holding a receipt.
'
' So this workbook does what Excel is actually better at: the member roll and
' the plan list in bulk, and a straight look at who expires when.
' ============================================================================

Public Const APP_TITLE As String = "Membership Management"
Public Const PRODUCT_FOLDER As String = "MembershipManager"
Public Const DB_FILE As String = "membership.db"
Public Const RECEIPT_PREFIX As String = "MEM"
Public Const ENTRY_TYPE As String = "membership"
Public Const ENTRY_MEMO As String = "Membership"

' ---------------------------------------------------------------- dashboard

Public Function DashboardSql() As String
    DashboardSql = _
        "SELECT " & _
        " (SELECT COUNT(*) FROM members WHERE active = 1)," & _
        " (SELECT COUNT(*) FROM plans WHERE active = 1)," & _
        " (SELECT COUNT(DISTINCT member_id) FROM subscriptions" & _
        "    WHERE ends_on >= date('now'))," & _
        " (SELECT COALESCE(SUM(amount), 0) FROM payments)," & _
        " (SELECT COUNT(DISTINCT member_id) FROM subscriptions" & _
        "    WHERE ends_on >= date('now')" & _
        "      AND ends_on <= date('now', '+7 day'))," & _
        " (SELECT COUNT(*) FROM check_ins WHERE substr(at, 1, 10) = date('now'))"
End Function

Public Function RecentColumnCount() As Long
    RecentColumnCount = 6
End Function

Public Function RecentSql() As String
    RecentSql = _
        "SELECT p.receipt_no, substr(p.at, 1, 16), m.name, p.amount," & _
        "       p.method, p.operator" & _
        "  FROM payments p JOIN members m ON m.id = p.member_id" & _
        " ORDER BY p.id DESC LIMIT 14"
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
        Case 1: GridSheet = "Members"
        Case 2: GridSheet = "Plans"
        Case 3: GridSheet = "Subscriptions"
        Case 4: GridSheet = "Payments"
    End Select
End Function

Public Function GridColumns(ByVal i As Long) As Long
    Select Case i
        Case 1: GridColumns = 6
        Case 2: GridColumns = 5
        Case 3: GridColumns = 7
        Case 4: GridColumns = 7
    End Select
End Function

Public Function GridRequired(ByVal i As Long) As Variant
    Select Case i
        Case 1: GridRequired = Array(2, 3)
        Case 2: GridRequired = Array(2, 3, 4)
        Case 3: GridRequired = Array(2)
        Case 4: GridRequired = Array(2)
    End Select
End Function

Public Function GridSelect(ByVal i As Long) As String
    Select Case i
        Case 1: GridSelect = MembersSql()
        Case 2: GridSelect = PlansSql()
        Case 3: GridSelect = SubscriptionsSql()
        Case 4: GridSelect = PaymentsSql()
    End Select
End Function

Public Function GridSelectParams(ByVal i As Long) As Variant
    GridSelectParams = Array()
End Function

''' Subscriptions and Payments have no insert or update: they are what the
''' app wrote when it sold a plan and took the money, and a second place that
''' can rewrite them is a second version of the truth.
Public Function GridInsert(ByVal i As Long) As String
    Select Case i
        Case 1: GridInsert = MemberAddSql()
        Case 2: GridInsert = PlanAddSql()
    End Select
End Function

Public Function GridInsertParams(ByVal i As Long, ByVal ws As Worksheet, _
                                 ByVal r As Long) As Variant
    Select Case i
        Case 1: GridInsertParams = MemberAddParams(ws, r)
        Case 2: GridInsertParams = PlanAddParams(ws, r)
        Case Else: GridInsertParams = Array()
    End Select
End Function

Public Function GridUpdate(ByVal i As Long) As String
    Select Case i
        Case 1: GridUpdate = MemberSaveSql()
        Case 2: GridUpdate = PlanSaveSql()
    End Select
End Function

Public Function GridUpdateParams(ByVal i As Long, ByVal ws As Worksheet, _
                                 ByVal r As Long) As Variant
    Select Case i
        Case 1: GridUpdateParams = MemberSaveParams(ws, r)
        Case 2: GridUpdateParams = PlanSaveParams(ws, r)
        Case Else: GridUpdateParams = Array()
    End Select
End Function

Public Sub FillGridSelectors(ByVal i As Long)
    ' Nothing to fill: neither editable grid has a column that names a row in
    ' another table.
End Sub

' ---------------------------------------------------------------- members

Public Function MembersSql() As String
    MembersSql = _
        "SELECT id, member_no, name, phone, joined_at, active" & _
        "  FROM members ORDER BY name"
End Function

Public Function MemberAddSql() As String
    MemberAddSql = _
        "INSERT INTO members (member_no, name, phone, joined_at, active)" & _
        " VALUES (?, ?, ?, ?, ?)"
End Function

Public Function MemberAddParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    MemberAddParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        Trim$(CStr(ws.Cells(r, 3).Value)), _
        Trim$(CStr(ws.Cells(r, 4).Value)), _
        JoinedOn(ws.Cells(r, 5).Value), _
        Flag(ws.Cells(r, 6).Value))
End Function

Public Function MemberSaveSql() As String
    MemberSaveSql = _
        "UPDATE members SET member_no = ?, name = ?, phone = ?," & _
        " joined_at = ?, active = ? WHERE id = ?"
End Function

Public Function MemberSaveParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    MemberSaveParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        Trim$(CStr(ws.Cells(r, 3).Value)), _
        Trim$(CStr(ws.Cells(r, 4).Value)), _
        JoinedOn(ws.Cells(r, 5).Value), _
        Flag(ws.Cells(r, 6).Value), _
        CLng(mod_App.Num(ws.Cells(r, 1).Value)))
End Function

''' Blank means today. `joined_at` is NOT NULL and a member has to have
''' joined on some day; the day they were typed in is the honest guess.
Private Function JoinedOn(ByVal v As Variant) As String
    If mod_App.IsBlank(v) Then
        JoinedOn = mod_App.IsoNow()
    Else
        JoinedOn = mod_App.IsoDate(v)
    End If
End Function

' ------------------------------------------------------------------ plans

Public Function PlansSql() As String
    PlansSql = "SELECT id, name, price, days, active FROM plans ORDER BY name"
End Function

Public Function PlanAddSql() As String
    PlanAddSql = _
        "INSERT INTO plans (name, price, days, active) VALUES (?, ?, ?, ?)"
End Function

Public Function PlanAddParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    PlanAddParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        mod_App.Num(ws.Cells(r, 3).Value), _
        CLng(mod_App.Num(ws.Cells(r, 4).Value)), _
        Flag(ws.Cells(r, 5).Value))
End Function

Public Function PlanSaveSql() As String
    PlanSaveSql = _
        "UPDATE plans SET name = ?, price = ?, days = ?, active = ? WHERE id = ?"
End Function

Public Function PlanSaveParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    PlanSaveParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        mod_App.Num(ws.Cells(r, 3).Value), _
        CLng(mod_App.Num(ws.Cells(r, 4).Value)), _
        Flag(ws.Cells(r, 5).Value), _
        CLng(mod_App.Num(ws.Cells(r, 1).Value)))
End Function

' -------------------------------------------------- subscriptions (read)

''' Ordered by expiry, because the question this sheet answers is "who runs
''' out next".
Public Function SubscriptionsSql() As String
    SubscriptionsSql = _
        "SELECT s.id, m.member_no, m.name, pl.name, s.starts_on, s.ends_on," & _
        "       s.price" & _
        "  FROM subscriptions s" & _
        "  JOIN members m ON m.id = s.member_id" & _
        "  JOIN plans pl ON pl.id = s.plan_id" & _
        " ORDER BY s.ends_on"
End Function

' ------------------------------------------------------- payments (read)

Public Function PaymentsSql() As String
    PaymentsSql = _
        "SELECT p.id, p.receipt_no, substr(p.at, 1, 16), m.name, p.amount," & _
        "       p.method, p.operator" & _
        "  FROM payments p JOIN members m ON m.id = p.member_id" & _
        " ORDER BY p.id DESC"
End Function

' ---------------------------------------------------------------- helpers

''' 1 unless somebody clearly meant otherwise. A blank Active column on a
''' pasted-in register means "a member", not "a member who cannot come in".
Public Function Flag(ByVal v As Variant) As Long
    If mod_App.IsBlank(v) Then Flag = 1: Exit Function
    Select Case LCase$(Trim$(CStr(v)))
        Case "0", "no", "n", "false", "inactive", "lapsed": Flag = 0
        Case Else: Flag = 1
    End Select
End Function

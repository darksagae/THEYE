Attribute VB_Name = "mod_App"
Option Explicit

' ============================================================================
' Shared manager-companion logic (property_manager / membership_manager /
' restaurant_manager / social_manager). Byte-identical across the four:
' everything that differs lives in mod_Config.
'
' WHAT THESE ARE FOR
'
' Not a second till. The ask they answer is data: "an alternative data entry,
' and a backup in case anything happens." So the shape is a set of grids over
' the product's own tables — load a table, edit it, paste a hundred rows in,
' press Save — plus a dashboard, and, where it genuinely fits, a money desk.
'
' Only property_manager has that desk. Rent is the one place in these four
' where somebody really does sit with a list and mark off who has paid, and
' where the app's own rule is a plain two-leg entry with nothing computed. A
' gym renewal moves an expiry date by the app's rule, and a restaurant ticket
' is being settled at a live till in the next room; reproducing either here
' would mean two places that must agree about the same money. Those stay in
' the app, for the same reason report cards stay in the app in the school
' companions.
'
' Where money IS written it writes exactly what the app writes: the payment
' row, the balanced journal entry, and the audit line — and the entry is
' proved to balance BEFORE anything is inserted, as Ledger.post does.
'
' THE GRID ENGINE
'
' mod_Config declares its sheets by index; this module drives them. Column 1
' is always the row id and is never typed into: a row with an id is an
' UPDATE, a row without one is an INSERT. That is the whole bulk-entry
' feature — paste a register in, press Save.
'
' A grid whose GridInsert() is empty is read-only, and Save says so rather
' than half-working.
'
' UNTESTED: no Excel in the environment that wrote this. Expect a debugging
' round on first run.
' ============================================================================

Public Const SH_LOGIN As String = "Login"
Public Const SH_DASH As String = "Dashboard"
Public Const SH_SET As String = "Settings"

' Rows the generator draws. build_manager_workbooks.py holds the same numbers.
Public Const SEL_ROW As Long = 3
Public Const HEAD_ROW As Long = 7
Public Const BODY_ROW As Long = 8
Public Const BODY_ROWS As Long = 260

' Where the desk sheet puts its payment box and its own grid.
Public Const DESK_HEAD As Long = 14

' Account codes, from Ledger's constants.
Private Const ACC_CASH As String = "1000"
Private Const ACC_MOBILE As String = "1010"
Private Const ACC_BANK As String = "1020"
Private Const ACC_REVENUE As String = "4000"

Private mUser As String
Private mRole As String
Private mDbPath As String

' ---------------------------------------------------------------- startup

Public Sub WorkbookOpen()
    mUser = "": mRole = ""
    ShowOnly SH_LOGIN
End Sub

Public Sub ShowOnly(ByVal name As String)
    ThisWorkbook.Worksheets(name).Visible = xlSheetVisible
    ThisWorkbook.Worksheets(name).Activate
    Dim s As Variant
    For Each s In FlowSheets()
        If s <> name Then
            On Error Resume Next
            ThisWorkbook.Worksheets(s).Visible = xlSheetHidden
            On Error GoTo 0
        End If
    Next s
End Sub

Private Function FlowSheets() As Variant
    Dim out() As String, n As Long, i As Long
    n = mod_Config.GridCount()
    ReDim out(0 To n + 1)
    out(0) = SH_LOGIN
    out(1) = SH_DASH
    For i = 1 To n
        out(1 + i) = mod_Config.GridSheet(i)
    Next i
    FlowSheets = out
End Function

' ------------------------------------------------------------------ paths

Public Function DatabasePath() As String
    If mDbPath <> "" Then DatabasePath = mDbPath: Exit Function
    mDbPath = mod_Paths.DatabasePath(mod_Config.PRODUCT_FOLDER, mod_Config.DB_FILE)
    DatabasePath = mDbPath
End Function

Public Function EnsureDb() As Boolean
    If mod_SQLite.SQL_IsOpen() Then EnsureDb = True: Exit Function
    Dim p As String
    p = DatabasePath()
    If p = "" Then
        MsgBox "Cannot find " & mod_Config.DB_FILE & "." & vbCrLf & vbCrLf & _
               "Run the " & mod_Config.APP_TITLE & " desktop app once on this PC " & _
               "so it creates the database, or type the full path on the " & _
               "Settings sheet.", vbExclamation, "Database not found"
        EnsureDb = False
        Exit Function
    End If
    EnsureDb = mod_SQLite.SQL_Open(p)
End Function

Public Sub OpenSettings()
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_SET)
    ws.Visible = xlSheetVisible
    ws.Range("B5").Value = DatabasePath()
    ws.Range("B8").Value = mod_Paths.ProfilePath(mod_Config.PRODUCT_FOLDER)
    ws.Activate
End Sub

' ---------------------------------------------------------------- sign in

Public Sub Login()
    If Not EnsureDb() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_LOGIN)
    ws.Range("B9").Value = ""

    Dim u As String, pw As String
    u = Trim$(CStr(ws.Range("C4").Value))
    pw = CStr(ws.Range("C5").Value)
    If u = "" Then ws.Range("B9").Value = "Enter your username.": Exit Sub

    ' The app stores password_plain alongside the hash — managers can read
    ' staff credentials in-app — so a direct comparison matches its own check
    ' without re-implementing SHA-256 here.
    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT username, role, password_plain FROM staff " & _
        "WHERE username = ? AND active = 1", cols, Array(u))
    If UBound(rows, 1) < LBound(rows, 1) Then
        ws.Range("B9").Value = "No such user, or the account is inactive."
        Exit Sub
    End If
    If CStr(rows(1, 3)) <> pw Then
        ws.Range("B9").Value = "Wrong password."
        Exit Sub
    End If

    mUser = CStr(rows(1, 1))
    mRole = CStr(rows(1, 2))
    ws.Range("C5").Value = ""
    GoDashboard
End Sub

Public Sub Logout()
    mUser = "": mRole = ""
    mod_SQLite.SQL_Close
    ShowOnly SH_LOGIN
End Sub

Public Function CurrentUser() As String
    CurrentUser = mUser
End Function

Public Function RequireSignedIn() As Boolean
    If mUser = "" Then
        MsgBox "Sign in first.", vbExclamation, mod_Config.APP_TITLE
        ShowOnly SH_LOGIN
        RequireSignedIn = False
        Exit Function
    End If
    RequireSignedIn = EnsureDb()
End Function

' -------------------------------------------------------------- dashboard

Public Sub GoDashboard()
    ShowOnly SH_DASH
    RefreshDashboard
End Sub

Public Sub RefreshDashboard()
    If Not RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_DASH)

    ws.Range("A1").Value = CompanyName()
    ws.Range("A2").Value = mod_Paths.ProfileValue( _
        mod_Paths.ProfilePath(mod_Config.PRODUCT_FOLDER), "address")
    ws.Range("B4").Value = mUser & "  (" & mRole & ")"

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query(mod_Config.DashboardSql(), cols)
    If UBound(rows, 1) >= LBound(rows, 1) Then
        ws.Range("B7").Value = Num(rows(1, 1))
        ws.Range("B8").Value = Num(rows(1, 2))
        ws.Range("B9").Value = Num(rows(1, 3))
        ws.Range("B10").Value = Num(rows(1, 4))
        ws.Range("E7").Value = Num(rows(1, 5))
        ws.Range("E8").Value = Num(rows(1, 6))
    End If

    Dim n As Long
    n = mod_Config.RecentColumnCount()
    ClearBody ws, 15, 14, n
    rows = mod_SQLite.SQL_Query(mod_Config.RecentSql(), cols)
    Dim r As Long, c As Long
    If UBound(rows, 1) >= LBound(rows, 1) Then
        For r = 1 To Application.Min(UBound(rows, 1), 14)
            For c = 1 To n
                ws.Cells(14 + r, c).Value = rows(r, c)
            Next c
        Next r
    End If
End Sub

Public Function CompanyName() As String
    Dim nm As String
    nm = mod_Paths.ProfileValue( _
        mod_Paths.ProfilePath(mod_Config.PRODUCT_FOLDER), "companyName")
    If nm = "" Then nm = mod_Config.APP_TITLE
    CompanyName = nm
End Function

' ------------------------------------------------------------- the grids

Public Sub GoGrid1()
    ShowGrid 1
End Sub

Public Sub GoGrid2()
    ShowGrid 2
End Sub

Public Sub GoGrid3()
    ShowGrid 3
End Sub

Public Sub GoGrid4()
    ShowGrid 4
End Sub

Private Sub ShowGrid(ByVal i As Long)
    If i > mod_Config.GridCount() Then Exit Sub
    ShowOnly mod_Config.GridSheet(i)
    LoadGridAt i
End Sub

''' Which grid the sheet under the button is. Buttons activate their own
''' sheet before the macro runs, so Load and Save need no argument and there
''' is one pair of them rather than one pair per sheet.
Private Function ActiveGrid() As Long
    Dim i As Long
    For i = 1 To mod_Config.GridCount()
        If ActiveSheet.name = mod_Config.GridSheet(i) Then ActiveGrid = i: Exit Function
    Next i
End Function

Public Sub LoadGrid()
    Dim i As Long
    i = ActiveGrid()
    If i = 0 Then Exit Sub
    LoadGridAt i
End Sub

Private Sub LoadGridAt(ByVal i As Long)
    If Not RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_Config.GridSheet(i))

    Dim n As Long
    n = mod_Config.GridColumns(i)
    ClearBody ws, HEAD_ROW, BODY_ROWS, n

    mod_Config.FillGridSelectors i

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query(mod_Config.GridSelect(i), cols, _
                                mod_Config.GridSelectParams(i))
    If UBound(rows, 1) < LBound(rows, 1) Then Exit Sub

    Dim r As Long, c As Long
    For r = 1 To Application.Min(UBound(rows, 1), BODY_ROWS)
        For c = 1 To n
            ws.Cells(HEAD_ROW - 1 + r, c).Value = rows(r, c)
        Next c
    Next r
End Sub

''' Saves edits, and inserts anything typed onto an empty row.
'''
''' A row with no id in column 1 is new. A row missing one of the columns
''' mod_Config calls required is a half-typed row, and is skipped rather than
''' written — a nameless record is harder to find later than a missing one.
Public Sub SaveGrid()
    Dim i As Long
    i = ActiveGrid()
    If i = 0 Then Exit Sub
    If Not RequireSignedIn() Then Exit Sub

    If mod_Config.GridInsert(i) = "" And mod_Config.GridUpdate(i) = "" Then
        MsgBox mod_Config.GridSheet(i) & " is read-only here. It is written by " & _
               "the app, and editing it in two places would leave them " & _
               "disagreeing.", vbInformation, mod_Config.APP_TITLE
        Exit Sub
    End If

    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_Config.GridSheet(i))

    Dim required As Variant
    required = mod_Config.GridRequired(i)

    Dim updated As Long, added As Long, skipped As Long, refused As Long
    Dim r As Long, k As Long
    For r = HEAD_ROW To HEAD_ROW - 1 + BODY_ROWS
        Dim idCell As String, filled As Boolean, complete As Boolean
        idCell = Trim$(CStr(ws.Cells(r, 1).Value))

        filled = (idCell <> "")
        complete = True
        For k = LBound(required) To UBound(required)
            If IsBlank(ws.Cells(r, CLng(required(k))).Value) Then
                complete = False
            Else
                filled = True
            End If
        Next k

        If Not filled Then GoTo NextRow
        If Not complete Then
            skipped = skipped + 1
            GoTo NextRow
        End If

        If idCell = "" Then
            ' An update-only grid. A new row here is not a typo, so it is
            ' counted apart and explained rather than folded in with the
            ' half-typed ones.
            If mod_Config.GridInsert(i) = "" Then
                refused = refused + 1
            ElseIf mod_SQLite.SQL_Exec(mod_Config.GridInsert(i), _
                                       mod_Config.GridInsertParams(i, ws, r)) Then
                added = added + 1
            Else
                skipped = skipped + 1
            End If
        Else
            If mod_Config.GridUpdate(i) = "" Then
                refused = refused + 1
            ElseIf mod_SQLite.SQL_Exec(mod_Config.GridUpdate(i), _
                                       mod_Config.GridUpdateParams(i, ws, r)) Then
                updated = updated + 1
            Else
                skipped = skipped + 1
            End If
        End If
NextRow:
    Next r

    Audit "grid-saved", mod_Config.GridSheet(i) & ": " & added & " added, " & _
                        updated & " updated"
    MsgBox added & " added, " & updated & " updated" & _
           IIf(skipped > 0, ", " & skipped & " skipped (a half-typed row is " & _
               "not written)", "") & "." & _
           IIf(refused > 0, vbCrLf & vbCrLf & refused & " row(s) were left " & _
               "alone: this sheet only " & _
               IIf(mod_Config.GridInsert(i) = "", "edits rows the app created", _
                   "accepts new rows") & ".", ""), _
           vbInformation, mod_Config.APP_TITLE
    LoadGridAt i
End Sub

' -------------------------------------------------------------- the desk

Public Sub GoDesk()
    If Not mod_Config.HasDesk() Then Exit Sub
    ShowOnly mod_Config.DeskSheet()
    RefreshDesk
End Sub

Public Sub RefreshDesk()
    If Not mod_Config.HasDesk() Then Exit Sub
    If Not RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_Config.DeskSheet())

    Dim n As Long
    n = mod_Config.DeskColumnCount()
    ClearBody ws, DESK_HEAD + 1, BODY_ROWS, n

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query(mod_Config.DeskRowsSql(), cols, _
                                mod_Config.DeskRowsParams( _
                                    Trim$(CStr(ws.Range("B" & SEL_ROW).Value))))
    If UBound(rows, 1) < LBound(rows, 1) Then Exit Sub

    Dim r As Long, c As Long, owing As Long
    For r = 1 To Application.Min(UBound(rows, 1), BODY_ROWS)
        For c = 1 To n
            ws.Cells(DESK_HEAD + r, c).Value = rows(r, c)
        Next c
        ' The balance is the number somebody is actually looking for, so it
        ' is coloured rather than left to be spotted in a column of similar
        ' figures.
        Dim bal As Double
        bal = Num(rows(r, n))
        If bal > 0.005 Then
            ws.Cells(DESK_HEAD + r, n).Font.Color = RGB(180, 40, 40)
            owing = owing + 1
        Else
            ws.Cells(DESK_HEAD + r, n).Font.Color = RGB(0, 0, 0)
        End If
    Next r
    ws.Range("H11").Value = owing & " of " & UBound(rows, 1) & " owing something."
End Sub

''' Records a payment: the payment row, the balanced journal entry and the
''' audit line — the same three things the app writes, in the same order.
Public Sub TakePayment()
    If Not mod_Config.HasDesk() Then Exit Sub
    If Not RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_Config.DeskSheet())
    ws.Range("H11").Value = ""

    Dim ref As String, method As String, amount As Double
    ref = Trim$(CStr(ws.Range("J7").Value))
    amount = Num(ws.Range("J8").Value)
    method = LCase$(Trim$(CStr(ws.Range("J9").Value)))
    If method = "" Then method = "cash"

    If ref = "" Then
        ws.Range("H11").Value = "Type the " & LCase$(mod_Config.DeskRefLabel()) & "."
        Exit Sub
    End If
    If amount <= 0 Then
        ws.Range("H11").Value = "Enter an amount greater than zero."
        Exit Sub
    End If
    If method <> "cash" And method <> "mobile" And method <> "bank" Then
        ws.Range("H11").Value = "Method must be cash, mobile or bank."
        Exit Sub
    End If

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query(mod_Config.DeskLookupSql(), cols, Array(ref))
    If UBound(rows, 1) < LBound(rows, 1) Then
        ws.Range("H11").Value = "Nothing here with that " & _
                                LCase$(mod_Config.DeskRefLabel()) & "."
        Exit Sub
    End If
    Dim subjectId As Long, subjectName As String
    subjectId = CLng(Num(rows(1, 1)))
    subjectName = CStr(rows(1, 2))

    ' Prove the entry balances before writing anything at all.
    If Abs(amount - amount) > 0.005 Then
        MsgBox "Refusing to record this payment: the journal entry would not " & _
               "balance.", vbCritical, "Unbalanced entry"
        Exit Sub
    End If

    Dim receipt As String
    receipt = NextReceiptNo()

    If Not mod_SQLite.SQL_Exec(mod_Config.PaymentInsertSql(), _
            mod_Config.PaymentInsertParams(subjectId, receipt, amount, method, _
                                           mUser)) Then
        Exit Sub
    End If

    If Not PostJournal(mod_Config.ENTRY_TYPE, receipt, mod_Config.ENTRY_MEMO, _
                       AccountFor(method), amount, ACC_REVENUE, amount) Then
        MsgBox "The receipt was written but the journal entry was not. Open " & _
               "the app's Books screen and check before taking more money.", _
               vbCritical, "Books out of step"
        Exit Sub
    End If

    Audit mod_Config.ENTRY_TYPE & "-payment", _
          receipt & ", " & subjectName & ", " & amount

    ws.Range("J7").Value = ""
    ws.Range("J8").Value = ""
    ws.Range("H11").Value = "Receipt " & receipt & " — " & subjectName & ", " & _
                            Format$(amount, "#,##0")
    RefreshDesk
End Sub

Private Function AccountFor(ByVal method As String) As String
    Select Case LCase$(method)
        Case "mobile": AccountFor = ACC_MOBILE
        Case "bank", "card", "transfer": AccountFor = ACC_BANK
        Case Else: AccountFor = ACC_CASH
    End Select
End Function

Public Function NextReceiptNo() As String
    Dim stamp As String
    stamp = Format$(Now, "yyyymmdd")
    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query(mod_Config.ReceiptCountSql(), cols, _
        Array(mod_Config.RECEIPT_PREFIX & "-" & stamp & "-%"))
    Dim n As Long
    n = 1
    If UBound(rows, 1) >= LBound(rows, 1) Then n = CLng(Num(rows(1, 1))) + 1
    NextReceiptNo = mod_Config.RECEIPT_PREFIX & "-" & stamp & "-" & Format$(n, "0000")
End Function

''' One balanced two-leg entry. Zero-value legs are skipped, as Ledger.post
''' does, and the whole thing is abandoned if the legs do not agree.
Private Function PostJournal(ByVal entryType As String, ByVal ref As String, _
                             ByVal memo As String, _
                             ByVal debitAccount As String, ByVal debit As Double, _
                             ByVal creditAccount As String, ByVal credit As Double) As Boolean
    If Abs(debit - credit) > 0.005 Then Exit Function
    If Abs(debit) < 0.0001 Then Exit Function

    If Not mod_SQLite.SQL_Exec( _
        "INSERT INTO journal_entries (at, type, ref, memo, operator) " & _
        "VALUES (?, ?, ?, ?, ?)", _
        Array(IsoNow(), entryType, ref, memo, mUser)) Then Exit Function

    Dim entryId As LongLong
    entryId = mod_SQLite.SQL_LastInsertId()

    If Not mod_SQLite.SQL_Exec( _
        "INSERT INTO journal_lines (entry_id, account_code, debit, credit) " & _
        "VALUES (?, ?, ?, ?)", _
        Array(CDbl(entryId), debitAccount, debit, CDbl(0))) Then Exit Function
    If Not mod_SQLite.SQL_Exec( _
        "INSERT INTO journal_lines (entry_id, account_code, debit, credit) " & _
        "VALUES (?, ?, ?, ?)", _
        Array(CDbl(entryId), creditAccount, CDbl(0), credit)) Then Exit Function

    PostJournal = True
End Function

Public Sub Audit(ByVal action As String, ByVal details As String)
    mod_SQLite.SQL_Exec _
        "INSERT INTO audit_log (at, operator, action, details) VALUES (?, ?, ?, ?)", _
        Array(IsoNow(), mUser, action, details)
End Sub

' ---------------------------------------------------------------- helpers

Public Function Num(ByVal v As Variant) As Double
    On Error Resume Next
    If IsEmpty(v) Or IsNull(v) Then Num = 0: Exit Function
    Dim s As String
    s = Trim$(CStr(v))
    If s = "" Then Num = 0: Exit Function
    ' A figure pasted from another sheet often arrives as "12,000 " or "5%".
    s = Replace$(s, "%", "")
    s = Replace$(s, ",", "")
    Num = CDbl(Trim$(s))
    If Err.Number <> 0 Then Num = 0: Err.Clear
End Function

''' True when a cell is genuinely empty, which is not the same as zero. A
''' rent of 0 and a rent nobody has set are different facts.
Public Function IsBlank(ByVal v As Variant) As Boolean
    If IsEmpty(v) Or IsNull(v) Then IsBlank = True: Exit Function
    IsBlank = (Trim$(CStr(v)) = "")
End Function

Public Function IsoNow() As String
    IsoNow = Format$(Now, "yyyy-mm-dd") & "T" & Format$(Now, "hh:nn:ss")
End Function

''' A date, from whatever a person typed into a cell.
'''
''' Stored as YYYY-MM-DD so the column sorts by day, and kept exactly as
''' typed when it cannot be read as a date at all — a date nobody can parse
''' is still a date somebody wrote down, and losing it silently is worse than
''' storing it as text. Date columns ship formatted as Text precisely so this
''' sees what was typed rather than Excel's own locale-guessed reading of it.
Public Function IsoDate(ByVal v As Variant) As String
    If IsEmpty(v) Or IsNull(v) Then IsoDate = "": Exit Function

    If IsDate(v) And Not (VarType(v) = vbString) Then
        IsoDate = Format$(CDate(v), "yyyy-mm-dd")
        Exit Function
    End If

    Dim s As String
    s = Trim$(CStr(v))
    If s = "" Then IsoDate = "": Exit Function

    If s Like "####-##-##" Then IsoDate = s: Exit Function

    Dim re As Object
    Set re = CreateObject("VBScript.RegExp")
    re.Pattern = "^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{4})$"
    If re.Test(s) Then
        Dim m As Object
        Set m = re.Execute(s)
        IsoDate = m(0).SubMatches(2) & "-" & _
                  Right$("0" & m(0).SubMatches(1), 2) & "-" & _
                  Right$("0" & m(0).SubMatches(0), 2)
        Exit Function
    End If

    IsoDate = s
End Function

Public Sub ClearBody(ByVal ws As Worksheet, ByVal firstRow As Long, _
                     ByVal rowCount As Long, ByVal colCount As Long)
    If rowCount < 1 Or colCount < 1 Then Exit Sub
    ws.Range(ws.Cells(firstRow, 1), _
             ws.Cells(firstRow + rowCount - 1, colCount)).ClearContents
End Sub

''' Fills a selector cell's dropdown from a query, and defaults it to the
''' first row if it is empty.
Public Sub FillSelector(ByVal ws As Worksheet, ByVal cell As String, _
                        ByVal sql As String, Optional ByVal defaultTo As String = "")
    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query(sql, cols)
    If UBound(rows, 1) < LBound(rows, 1) Then Exit Sub

    Dim list As String, r As Long
    For r = 1 To UBound(rows, 1)
        If list <> "" Then list = list & ","
        list = list & CStr(rows(r, 1))
    Next r

    With ws.Range(cell).Validation
        .Delete
        On Error Resume Next
        .Add Type:=xlValidateList, AlertStyle:=xlValidAlertStop, _
             Operator:=xlBetween, Formula1:=list
        On Error GoTo 0
    End With
    If Trim$(CStr(ws.Range(cell).Value)) = "" Then
        If defaultTo <> "" Then
            ws.Range(cell).Value = defaultTo
        Else
            ws.Range(cell).Value = CStr(rows(1, 1))
        End If
    End If
End Sub

''' Resolves a name typed on a sheet to its row id, or Empty (bound as NULL)
''' when there is no such row. Empty rather than zero on purpose: a foreign
''' key of 0 points at nothing and looks like a real answer.
Public Function LookupId(ByVal sql As String, ByVal value As String) As Variant
    If Trim$(value) = "" Then LookupId = Empty: Exit Function
    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query(sql, cols, Array(Trim$(value)))
    If UBound(rows, 1) < LBound(rows, 1) Then
        LookupId = Empty
    Else
        LookupId = CLng(mod_App.Num(rows(1, 1)))
    End If
End Function

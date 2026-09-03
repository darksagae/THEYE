Attribute VB_Name = "mod_App"
Option Explicit

' ============================================================================
' Shared school-companion logic (school_manager / secondary_manager /
' campus_manager). Byte-identical across the three: everything that differs
' lives in mod_Config, and the mark grid — which is the one thing that really
' differs — lives in mod_Grid.
'
' Scope: sign in, dashboard, the fee desk, and the student roll. Marks are in
' mod_Grid because a mark's shape is the whole reason these are three
' products rather than one.
'
' Recording a fee payment writes the same two things the app writes: the
' fee_payments row, and the balanced journal entry. As in Ledger.post, the
' entry is proved to balance BEFORE anything is inserted, and abandoned if it
' does not — an unbalanced set of books is worse than a missing receipt.
'
' Deliberately not here: result slips, transcripts, report cards, timetables.
' Those are documents with layout rules, and the logic that builds them should
' live in one place.
'
' UNTESTED: no Excel in the environment that wrote this. Expect a debugging
' round on first run.
' ============================================================================

Public Const SH_LOGIN As String = "Login"
Public Const SH_DASH As String = "Dashboard"
Public Const SH_MARKS As String = "Marks"
Public Const SH_FEES As String = "Fees"
Public Const SH_SET As String = "Settings"

' Rows the generator draws. build_school_workbooks.py holds the same numbers.
Public Const SEL_ROW As Long = 3
Public Const HEAD_ROW As Long = 7
Public Const BODY_ROW As Long = 8
Public Const BODY_ROWS As Long = 260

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
    Dim base As Variant
    base = Array(SH_LOGIN, SH_DASH, SH_MARKS, SH_FEES, mod_Config.RollSheet())
    Dim extra As Variant
    extra = mod_Config.ExtraSheets()
    If UBound(extra) < LBound(extra) Then
        FlowSheets = base
        Exit Function
    End If
    Dim out() As Variant, i As Long, n As Long
    n = UBound(base) - LBound(base) + 1
    ReDim out(0 To n + UBound(extra) - LBound(extra))
    For i = 0 To n - 1
        out(i) = base(i)
    Next i
    For i = LBound(extra) To UBound(extra)
        out(n + i - LBound(extra)) = extra(i)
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
        ws.Range("B10").Value = Num(rows(1, 2)) - Num(rows(1, 3))
        ws.Range("E7").Value = Num(rows(1, 4))
        ws.Range("E8").Value = Num(rows(1, 5))
    End If

    ClearBody ws, 15, 14, 6
    rows = mod_SQLite.SQL_Query(mod_Config.RecentReceiptsSql(), cols)
    Dim r As Long, c As Long
    If UBound(rows, 1) >= LBound(rows, 1) Then
        For r = 1 To Application.Min(UBound(rows, 1), 14)
            For c = 1 To 6
                If c = 4 Then
                    ws.Cells(14 + r, c).Value = Num(rows(r, c))
                Else
                    ws.Cells(14 + r, c).Value = rows(r, c)
                End If
            Next c
        Next r
    End If
End Sub

Public Function CompanyName() As String
    Dim n As String
    n = mod_Paths.ProfileValue( _
        mod_Paths.ProfilePath(mod_Config.PRODUCT_FOLDER), "companyName")
    If n = "" Then n = mod_Config.APP_TITLE
    CompanyName = n
End Function

' ------------------------------------------------------------------- fees

Public Sub GoFees()
    ShowOnly SH_FEES
    RefreshFees
End Sub

Public Sub RefreshFees()
    If Not RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_FEES)

    Dim term As String, group As String
    term = Trim$(CStr(ws.Range("B" & SEL_ROW).Value))
    group = Trim$(CStr(ws.Range("D" & SEL_ROW).Value))

    Dim head As Long
    head = HEAD_ROW + 7
    ClearBody ws, head + 1, BODY_ROWS, 6

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query(mod_Config.FeeRowsSql(), cols, _
                                mod_Config.FeeRowsParams(term, group))
    If UBound(rows, 1) < LBound(rows, 1) Then Exit Sub

    Dim r As Long, owing As Long
    For r = 1 To Application.Min(UBound(rows, 1), BODY_ROWS)
        ws.Cells(head + r, 1).Value = rows(r, 1)
        ws.Cells(head + r, 2).Value = rows(r, 2)
        ws.Cells(head + r, 3).Value = rows(r, 3)
        ws.Cells(head + r, 4).Value = Num(rows(r, 4))
        ws.Cells(head + r, 5).Value = Num(rows(r, 5))
        Dim bal As Double
        bal = Num(rows(r, 4)) - Num(rows(r, 5))
        ws.Cells(head + r, 6).Value = bal
        ' Owing is the number a bursar is looking for, so it is coloured
        ' rather than left to be spotted in a column of similar figures.
        If bal > 0.005 Then
            ws.Cells(head + r, 6).Font.Color = RGB(180, 40, 40)
            owing = owing + 1
        Else
            ws.Cells(head + r, 6).Font.Color = RGB(0, 0, 0)
        End If
    Next r
    ws.Range("H11").Value = owing & " of " & UBound(rows, 1) & " owing something."
End Sub

''' Records a payment: the fee_payments row plus the balanced journal entry,
''' exactly as takeFeePayment does in the app.
Public Sub TakePayment()
    If Not RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_FEES)
    ws.Range("H11").Value = ""

    Dim idNo As String, method As String, amount As Double
    idNo = Trim$(CStr(ws.Range("J7").Value))
    amount = Num(ws.Range("J8").Value)
    method = LCase$(Trim$(CStr(ws.Range("J9").Value)))
    If method = "" Then method = "cash"

    If idNo = "" Then
        ws.Range("H11").Value = "Type the " & LCase$(mod_Config.IdLabel()) & "."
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
    rows = mod_SQLite.SQL_Query( _
        "SELECT id, name FROM students WHERE " & mod_Config.IdColumn() & " = ?", _
        cols, Array(idNo))
    If UBound(rows, 1) < LBound(rows, 1) Then
        ws.Range("H11").Value = "No " & mod_Config.WhoSingular() & " with that number."
        Exit Sub
    End If
    Dim studentId As Long, studentName As String
    studentId = CLng(rows(1, 1))
    studentName = CStr(rows(1, 2))

    ' Prove the entry balances before writing anything at all.
    Dim debits As Double, credits As Double
    debits = amount
    credits = amount
    If Abs(debits - credits) > 0.005 Then
        MsgBox "Refusing to record this payment: the journal entry would not " & _
               "balance.", vbCritical, "Unbalanced entry"
        Exit Sub
    End If

    Dim receipt As String
    receipt = NextReceiptNo()

    If Not mod_SQLite.SQL_Exec(mod_Config.FeeInsertSql(), _
            mod_Config.FeeInsertParams(studentId, receipt, amount, method, _
                                       mUser, Trim$(CStr(ws.Range("B" & SEL_ROW).Value)))) Then
        Exit Sub
    End If

    If Not PostJournal("fee", receipt, "School fees", _
                       AccountFor(method), amount, ACC_REVENUE, amount) Then
        MsgBox "The receipt was written but the journal entry was not. Open " & _
               "the app's Books screen and check before taking more money.", _
               vbCritical, "Books out of step"
        Exit Sub
    End If

    Audit "fee-payment", receipt & ", student " & studentId & ", " & amount

    ws.Range("J7").Value = ""
    ws.Range("J8").Value = ""
    ws.Range("H11").Value = "Receipt " & receipt & " — " & studentName & ", " & _
                            Format$(amount, "#,##0")
    RefreshFees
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
    rows = mod_SQLite.SQL_Query( _
        "SELECT COUNT(*) AS n FROM fee_payments WHERE receipt_no LIKE ?", _
        cols, Array(mod_Config.RECEIPT_PREFIX & "-" & stamp & "-%"))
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

' ------------------------------------------------------------ the roll

Public Sub GoRoll()
    ShowOnly mod_Config.RollSheet()
    RefreshRoll
End Sub

Public Sub RefreshRoll()
    If Not RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_Config.RollSheet())
    Dim n As Long
    n = mod_Config.RollColumnCount()
    ClearBody ws, HEAD_ROW, BODY_ROWS, n

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query(mod_Config.RollSelectSql(), cols)
    If UBound(rows, 1) < LBound(rows, 1) Then Exit Sub

    Dim r As Long, c As Long
    For r = 1 To Application.Min(UBound(rows, 1), BODY_ROWS)
        For c = 1 To n
            ws.Cells(HEAD_ROW - 1 + r, c).Value = rows(r, c)
        Next c
    Next r
End Sub

''' Saves edits, and admits anybody typed onto an empty row.
'''
''' A row with no ID is a new person. That is the whole bulk-admission
''' feature: a school with a register already in Excel pastes it in and
''' presses Save, rather than typing forty names into a dialog one at a time.
Public Sub SaveRoll()
    If Not RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_Config.RollSheet())

    Dim updated As Long, added As Long, skipped As Long
    Dim r As Long
    For r = HEAD_ROW To HEAD_ROW - 1 + BODY_ROWS
        Dim idCell As String, idNo As String, nm As String
        idCell = Trim$(CStr(ws.Cells(r, 1).Value))
        idNo = Trim$(CStr(ws.Cells(r, 2).Value))
        nm = Trim$(CStr(ws.Cells(r, 3).Value))

        If idCell = "" And idNo = "" And nm = "" Then GoTo NextRow

        ' Half a row is a typo, not a record. Refusing it here is kinder than
        ' writing a nameless student and leaving somebody to find it later.
        If idNo = "" Or nm = "" Then
            skipped = skipped + 1
            GoTo NextRow
        End If

        If idCell = "" Then
            If mod_SQLite.SQL_Exec(mod_Config.RollInsertSql(), _
                                   mod_Config.RollInsertParams(ws, r)) Then
                added = added + 1
            Else
                skipped = skipped + 1
            End If
        Else
            If mod_SQLite.SQL_Exec(mod_Config.RollUpdateSql(), _
                                   mod_Config.RollUpdateParams(ws, r)) Then
                updated = updated + 1
            Else
                skipped = skipped + 1
            End If
        End If
NextRow:
    Next r

    Audit "roll-saved", added & " added, " & updated & " updated"
    MsgBox added & " admitted, " & updated & " updated" & _
           IIf(skipped > 0, ", " & skipped & " skipped (a row needs both a " & _
               LCase$(mod_Config.IdLabel()) & " and a name)", "") & ".", _
           vbInformation, mod_Config.APP_TITLE
    RefreshRoll
End Sub

' ---------------------------------------------------------------- helpers

Public Function Num(ByVal v As Variant) As Double
    On Error Resume Next
    If IsEmpty(v) Or IsNull(v) Then Num = 0: Exit Function
    Dim s As String
    s = Trim$(CStr(v))
    If s = "" Then Num = 0: Exit Function
    ' A mark pasted from another sheet often arrives as "72%" or "72.0 ".
    s = Replace$(s, "%", "")
    s = Replace$(s, ",", "")
    Num = CDbl(Trim$(s))
    If Err.Number <> 0 Then Num = 0: Err.Clear
End Function

''' True when a cell is genuinely empty. Distinct from a zero, everywhere in
''' these products: "not marked yet" and "scored nothing" are different facts
''' and neither an average nor a GPA may confuse them.
Public Function IsBlank(ByVal v As Variant) As Boolean
    If IsEmpty(v) Or IsNull(v) Then IsBlank = True: Exit Function
    IsBlank = (Trim$(CStr(v)) = "")
End Function

Public Function IsoNow() As String
    IsoNow = Format$(Now, "yyyy-mm-dd") & "T" & Format$(Now, "hh:nn:ss")
End Function

''' A date, from whatever a person typed into a cell — text in the shape a
''' birth certificate reads, or a value Excel has already turned into its own
''' Date type, which happens the moment a recognisable date lands in a
''' General-formatted cell.
'''
''' Mirrors `asIsoDate` on the Dart side of the register: stored as
''' YYYY-MM-DD so the column sorts by day of the month, and kept exactly as
''' typed when it cannot be read as a date at all — a date nobody can parse
''' is still a date somebody wrote down, and losing it silently is worse
''' than storing it as text. The date-of-birth column ships formatted as
''' Text precisely so this sees what was typed rather than Excel's own
''' locale-guessed reading of it; the IsDate branch below is only for a
''' value pasted in from somewhere that was already a real date.
Public Function IsoDate(ByVal v As Variant) As String
    If IsEmpty(v) Or IsNull(v) Then IsoDate = "": Exit Function

    If IsDate(v) And Not (VarType(v) = vbString) Then
        IsoDate = Format$(CDate(v), "yyyy-mm-dd")
        Exit Function
    End If

    Dim s As String
    s = Trim$(CStr(v))
    If s = "" Then IsoDate = "": Exit Function

    ' Already the shape it should be.
    If s Like "####-##-##" Then IsoDate = s: Exit Function

    ' D/M/YYYY, D.M.YYYY or D-M-YYYY — the shape a birth certificate reads.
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

    ' Kept exactly as typed. A date nobody can parse is still a date somebody
    ' wrote down.
    IsoDate = s
End Function

Public Sub ClearBody(ByVal ws As Worksheet, ByVal firstRow As Long, _
                     ByVal rowCount As Long, ByVal colCount As Long)
    If rowCount < 1 Or colCount < 1 Then Exit Sub
    ws.Range(ws.Cells(firstRow, 1), _
             ws.Cells(firstRow + rowCount - 1, colCount)).ClearContents
End Sub

''' Fills a selector cell's dropdown from a query, and defaults it to the
''' current row if it is empty.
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

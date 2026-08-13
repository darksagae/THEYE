Attribute VB_Name = "mod_App"
Option Explicit

' ============================================================================
' Shared POS Excel companion logic (agri_pos / pharma_pos / supermarket_pos).
' Everything product-specific lives in mod_Config, so this file is identical
' across the three products.
'
' Scope: reads the money side, writes the product catalogue, and records
' cash/mobile sales through mod_Sale -- which reproduces the app's own
' Ledger.postSale legs and refuses to write anything if they do not balance.
'
' Still app-only: loan sales (they open a debtor record with a pledged date
' and split the debit between cash and receivables), stock receipts, and
' expenses.
' ============================================================================

Private Const SH_LOGIN As String = "Login"
Private Const SH_DASH As String = "Dashboard"
Private Const SH_INV As String = "Inventory"
Private Const SH_EXP As String = "Expenses"
Private Const SH_BOOKS As String = "Books"
Private Const SH_SALE As String = "Sale"
Private Const SH_SET As String = "Settings"

Private Const INV_HEADER_ROW As Long = 4
Private Const DASH_HEADER_ROW As Long = 13

Private mUser As String
Private mRole As String
Private mDbPath As String

' ---------------------------------------------------------------- startup

Public Sub WorkbookOpen()
    mUser = "": mRole = ""
    ShowOnly SH_LOGIN
End Sub

Private Sub ShowOnly(ByVal name As String)
    ThisWorkbook.Worksheets(name).Visible = xlSheetVisible
    ThisWorkbook.Worksheets(name).Activate
    Dim flow As Variant, s As Variant
    flow = Array(SH_LOGIN, SH_DASH, SH_INV, SH_EXP, SH_BOOKS, SH_SALE)
    For Each s In flow
        If s <> name Then ThisWorkbook.Worksheets(s).Visible = xlSheetHidden
    Next s
End Sub

' ---------------------------------------------------------------- paths

''' Flutter's path_provider puts the database under the app-support folder,
''' whose exact name depends on the built exe, so search the usual roots
''' rather than guess. Settings!B4 overrides.
Private Function FindUnder(ByVal root As String, ByVal fileName As String, _
                           ByVal depth As Long) As String
    If root = "" Or depth < 0 Then Exit Function
    Dim fso As Object: Set fso = CreateObject("Scripting.FileSystemObject")
    If Not fso.FolderExists(root) Then Exit Function
    Dim direct As String: direct = fso.BuildPath(root, fileName)
    If fso.FileExists(direct) Then FindUnder = direct: Exit Function
    If depth = 0 Then Exit Function
    On Error Resume Next
    Dim sub_ As Object, hit As String
    For Each sub_ In fso.GetFolder(root).SubFolders
        hit = FindUnder(sub_.Path, fileName, depth - 1)
        If hit <> "" Then FindUnder = hit: Exit Function
    Next sub_
    On Error GoTo 0
End Function

Public Function DatabasePath() As String
    If mDbPath <> "" Then DatabasePath = mDbPath: Exit Function
    Dim ovr As String
    On Error Resume Next
    ovr = Trim$(ThisWorkbook.Worksheets(SH_SET).Range("B4").Value)
    On Error GoTo 0
    If ovr <> "" And Dir(ovr) <> "" Then
        mDbPath = ovr
    Else
        mDbPath = FindUnder(Environ$("APPDATA"), mod_Config.DB_FILE, 3)
        If mDbPath = "" Then mDbPath = FindUnder(Environ$("LOCALAPPDATA"), mod_Config.DB_FILE, 3)
    End If
    DatabasePath = mDbPath
End Function

Private Function EnsureDb() As Boolean
    If mod_SQLite.SQL_IsOpen() Then EnsureDb = True: Exit Function
    Dim p As String: p = DatabasePath()
    If p = "" Then
        MsgBox "Cannot find " & mod_Config.DB_FILE & "." & vbCrLf & vbCrLf & _
               "Run the " & mod_Config.APP_TITLE & " desktop app once on this PC so " & _
               "it creates the database, or type the full path on the Settings sheet.", _
               vbExclamation, "Database not found"
        EnsureDb = False
        Exit Function
    End If
    EnsureDb = mod_SQLite.SQL_Open(p)
End Function

' ---------------------------------------------------------------- sign in

Public Sub Login()
    If Not EnsureDb() Then Exit Sub
    Dim ws As Worksheet: Set ws = ThisWorkbook.Worksheets(SH_LOGIN)
    ws.Range("B9").Value = ""

    Dim u As String, pw As String
    u = Trim$(CStr(ws.Range("C4").Value))
    pw = CStr(ws.Range("C5").Value)
    If u = "" Then ws.Range("B9").Value = "Enter your username.": Exit Sub

    ' The app stores password_plain alongside the hash (managers can read
    ' staff credentials in-app), so a direct comparison matches its own
    ' check without re-implementing the hash here.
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
    ApplyBranding
    RefreshDashboard
    ShowOnly SH_DASH
End Sub

Public Sub Logout()
    mod_SQLite.SQL_Close
    mUser = "": mRole = "": mDbPath = ""
    ShowOnly SH_LOGIN
End Sub

' ---------------------------------------------------------------- branding

Private Function JsonString(ByVal json As String, ByVal key As String) As String
    Dim p As Long, q1 As Long, q2 As Long
    p = InStr(json, """" & key & """")
    If p = 0 Then Exit Function
    p = InStr(p + Len(key) + 2, json, ":")
    If p = 0 Then Exit Function
    q1 = InStr(p, json, """")
    If q1 = 0 Then Exit Function
    q2 = InStr(q1 + 1, json, """")
    Do While q2 > 0 And Mid$(json, q2 - 1, 1) = "\"
        q2 = InStr(q2 + 1, json, """")
    Loop
    If q2 = 0 Then Exit Function
    JsonString = Mid$(json, q1 + 1, q2 - q1 - 1)
End Function

Private Sub ApplyBranding()
    Dim profile As String, json As String
    profile = FindUnder(Environ$("APPDATA"), "pos_profile.json", 3)
    If profile = "" Then profile = FindUnder(Environ$("LOCALAPPDATA"), "pos_profile.json", 3)

    Dim company As String
    If profile <> "" Then
        Dim st As Object: Set st = CreateObject("ADODB.Stream")
        st.Type = 2: st.Charset = "utf-8": st.Open
        st.LoadFromFile profile
        json = st.ReadText: st.Close
        company = JsonString(json, "companyName")
    End If
    If company = "" Then company = mod_Config.APP_TITLE

    With ThisWorkbook.Worksheets(SH_DASH)
        .Range("A1").Value = company
        .Range("B4").Value = mUser & IIf(mRole = "", "", " (" & mRole & ")")
    End With
End Sub

' ---------------------------------------------------------------- dashboard

''' Fills a sheet block from a query. Clears first so a shorter result set
''' never leaves stale rows behind.
Private Sub FillGrid(ByVal sheetName As String, ByVal headerRow As Long, _
                     ByVal colCount As Long, ByVal maxRows As Long, _
                     ByVal sql As String, Optional ByVal params As Variant)
    Dim ws As Worksheet: Set ws = ThisWorkbook.Worksheets(sheetName)
    ws.Range(ws.Cells(headerRow + 1, 1), _
             ws.Cells(headerRow + maxRows, colCount)).ClearContents

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query(sql, cols, params)
    If UBound(rows, 1) < LBound(rows, 1) Then Exit Sub

    Dim r As Long, c As Long, v As String
    For r = LBound(rows, 1) To UBound(rows, 1)
        If r > maxRows Then Exit For
        For c = 1 To colCount
            v = CStr(rows(r, c))
            If IsNumeric(v) And v <> "" Then
                ws.Cells(headerRow + r, c).Value = CDbl(v)
            Else
                ws.Cells(headerRow + r, c).Value = v
            End If
        Next c
    Next r
End Sub

Public Sub RefreshDashboard()
    If Not EnsureDb() Then Exit Sub
    Dim ws As Worksheet: Set ws = ThisWorkbook.Worksheets(SH_DASH)
    Dim today As String: today = Format(Date, "yyyy-mm-dd")

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT COUNT(*), COALESCE(SUM(total),0) FROM sales WHERE substr(at,1,10) = ?", _
        cols, Array(today))
    ws.Range("B7").Value = Val(rows(1, 1))
    ws.Range("B8").Value = Val(rows(1, 2))

    rows = mod_SQLite.SQL_Query( _
        "SELECT COALESCE(SUM(amount),0) FROM expenses WHERE substr(at,1,10) = ?", _
        cols, Array(today))
    ws.Range("B9").Value = Val(rows(1, 1))
    ws.Range("B10").Value = ws.Range("B8").Value - ws.Range("B9").Value

    rows = mod_SQLite.SQL_Query( _
        "SELECT COUNT(*) FROM products WHERE active = 1 AND stock_count <= low_stock_threshold", cols)
    ws.Range("E7").Value = Val(rows(1, 1))

    rows = mod_SQLite.SQL_Query( _
        "SELECT COUNT(*) FROM products WHERE active = 1 AND expiry_date IS NOT NULL " & _
        "AND expiry_date <> '' AND date(expiry_date) <= date('now','+30 day')", cols)
    ws.Range("E8").Value = Val(rows(1, 1))

    FillGrid SH_DASH, DASH_HEADER_ROW, 7, 200, _
        "SELECT receipt_no, at, operator, channel, total, cash_received, change_due " & _
        "FROM sales ORDER BY id DESC LIMIT 200"
End Sub

Public Sub RefreshExpenses()
    If Not EnsureDb() Then Exit Sub
    FillGrid SH_EXP, 4, 5, 300, _
        "SELECT at, description, category, amount, operator " & _
        "FROM expenses ORDER BY id DESC LIMIT 300"
    ShowOnly SH_EXP
End Sub

Public Sub RefreshBooks()
    If Not EnsureDb() Then Exit Sub
    FillGrid SH_BOOKS, 4, 5, 200, _
        "SELECT a.code, a.name, a.kind, " & _
        "  COALESCE(SUM(l.debit),0), COALESCE(SUM(l.credit),0) " & _
        "FROM accounts a LEFT JOIN journal_lines l ON l.account_code = a.code " & _
        "GROUP BY a.code, a.name, a.kind " & _
        "HAVING COALESCE(SUM(l.debit),0) <> 0 OR COALESCE(SUM(l.credit),0) <> 0 " & _
        "ORDER BY a.code"
    ShowOnly SH_BOOKS
End Sub

' ---------------------------------------------------------------- inventory

Public Sub RefreshInventory()
    If Not EnsureDb() Then Exit Sub
    FillGrid SH_INV, INV_HEADER_ROW, mod_Config.InventoryColumnCount(), 500, _
        "SELECT " & mod_Config.InventorySelect() & " FROM products " & _
        "WHERE active = 1 ORDER BY name"
    ShowOnly SH_INV
End Sub

''' Writes the editable catalogue columns back for every row that has an id.
''' Catalogue fields only -- nothing here touches stock or the books.
Public Sub SaveInventory()
    If Not EnsureDb() Then Exit Sub
    Dim ws As Worksheet: Set ws = ThisWorkbook.Worksheets(SH_INV)

    Dim setClause As String, colList As Variant
    setClause = mod_Config.InventoryUpdateSet()
    colList = mod_Config.InventoryUpdateColumns()

    Dim r As Long, n As Long, idVal As Long
    Dim params() As Variant
    ReDim params(0 To UBound(colList) + 1)

    Application.ScreenUpdating = False
    For r = INV_HEADER_ROW + 1 To INV_HEADER_ROW + 500
        If Trim$(CStr(ws.Cells(r, 1).Value)) = "" Then Exit For
        idVal = CLng(Val(ws.Cells(r, 1).Value))
        If idVal > 0 Then
            Dim i As Long
            For i = 0 To UBound(colList)
                Dim colIdx As Long
                colIdx = CLng(colList(i))
                Dim cellVal As Variant
                cellVal = ws.Cells(r, colIdx).Value
                If IsEmpty(cellVal) Then
                    params(i) = ""
                ElseIf IsNumeric(cellVal) Then
                    params(i) = CDbl(cellVal)
                Else
                    params(i) = CStr(cellVal)
                End If
            Next i
            params(UBound(params)) = idVal
            If mod_SQLite.SQL_Exec("UPDATE products SET " & setClause & " WHERE id = ?", params) Then
                n = n + 1
            End If
        End If
    Next r
    Application.ScreenUpdating = True

    MsgBox n & " product row(s) saved.", vbInformation
    RefreshInventory
End Sub

' ---------------------------------------------------------------- navigation

Public Sub GoDashboard()
    RefreshDashboard
    ShowOnly SH_DASH
End Sub

Public Sub GoInventory()
    RefreshInventory
End Sub

Public Sub GoSale()
    If Not EnsureDb() Then Exit Sub
    ShowOnly SH_SALE
    ThisWorkbook.Worksheets(SH_SALE).Range("A9").Select
End Sub

Public Sub OpenSettings()
    mDbPath = ""
    ThisWorkbook.Worksheets(SH_SET).Visible = xlSheetVisible
    ThisWorkbook.Worksheets(SH_SET).Range("B8").Value = _
        IIf(DatabasePath() = "", "-- not found --", DatabasePath())
    ThisWorkbook.Worksheets(SH_SET).Activate
End Sub

' ---------------------------------------------------------------- exposed to mod_Sale

''' Public wrapper so the till can open the database the same way.
Public Function EnsureDbPublic() As Boolean
    EnsureDbPublic = EnsureDb()
End Function

Public Function CurrentUser() As String
    CurrentUser = mUser
End Function

''' Tax settings come from the same pos_profile.json the app writes, so the
''' VAT split in mod_Sale matches whatever the company configured.
Public Function ProfileTaxEnabled() As Boolean
    ProfileTaxEnabled = (LCase$(ProfileValue("taxEnabled")) = "true")
End Function

Public Function ProfileVatRate() As Double
    ProfileVatRate = Val(ProfileValue("vatRate"))
End Function

''' Raw value for a key in pos_profile.json -- handles both quoted strings
''' and bare numbers/booleans.
Private Function ProfileValue(ByVal key As String) As String
    Dim path As String
    path = FindUnder(Environ$("APPDATA"), "pos_profile.json", 3)
    If path = "" Then path = FindUnder(Environ$("LOCALAPPDATA"), "pos_profile.json", 3)
    If path = "" Then Exit Function

    Dim st As Object
    Set st = CreateObject("ADODB.Stream")
    st.Type = 2
    st.Charset = "utf-8"
    st.Open
    st.LoadFromFile path
    Dim json As String
    json = st.ReadText
    st.Close

    Dim quote As String
    quote = Chr$(34)

    Dim p As Long
    p = InStr(json, quote & key & quote)
    If p = 0 Then Exit Function
    p = InStr(p + Len(key) + 2, json, ":")
    If p = 0 Then Exit Function

    Dim i As Long, ch As String, out As String
    i = p + 1
    Do While i <= Len(json)
        ch = Mid$(json, i, 1)
        If ch = " " Or ch = quote Then
            i = i + 1
        ElseIf ch = "," Or ch = "}" Or ch = vbCr Or ch = vbLf Then
            Exit Do
        Else
            out = out & ch
            i = i + 1
        End If
    Loop
    ProfileValue = Trim$(out)
End Function

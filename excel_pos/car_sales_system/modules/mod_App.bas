Attribute VB_Name = "mod_App"
Option Explicit

' ============================================================================
' Car Sales System -- Excel pilot application logic.
'
' Sign-in checks the same credentials as the desktop app; quotations are
' written to the same sales_system.db, with invoiceType 'quotation' so the
' app lists them alongside its own. The tax numbers come straight off the
' TaxBreakdown sheet, so what's saved is exactly what was on screen.
' ============================================================================

Private Const SH_LOGIN As String = "Login"
Private Const SH_DASH As String = "Dashboard"
Private Const SH_QUOTE As String = "Quotation"
Private Const SH_TAX As String = "TaxBreakdown"
Private Const SH_SETTINGS As String = "Settings"
Private Const SH_README As String = "ReadMe"

Private mUser As String
Private mRole As String
Private mLoadedInvoiceId As Long   ' 0 = new, unsaved quotation

' ---------------------------------------------------------------- startup

Public Sub WorkbookOpen()
    mUser = ""
    mRole = ""
    mLoadedInvoiceId = 0
    ShowOnly SH_LOGIN
End Sub

''' Brings [name] to the front and hides the other *workflow* sheets, so the
''' workbook behaves like an app rather than a pile of tabs. ReadMe,
''' TaxBreakdown and Settings stay reachable at all times -- Settings in
''' particular has to be usable before sign-in, to fix a bad file path.
'''
''' xlSheetVeryHidden, not xlSheetHidden: a plain hidden sheet is two clicks
''' away from anyone (right-click a tab -> Unhide), no sign-in and no macro
''' access required. Very-hidden can only be revealed from the VBA editor,
''' which is the actual gate a copy of this file sitting on a shared OneDrive
''' needs -- someone opening it without the password should not be able to
''' see the last person's dashboard just by unhiding a sheet.
Private Sub ShowOnly(ByVal name As String)
    ThisWorkbook.Worksheets(name).Visible = xlSheetVisible
    ThisWorkbook.Worksheets(name).Activate

    Dim workflow As Variant, sheetName As Variant
    workflow = Array(SH_LOGIN, SH_DASH, SH_QUOTE)
    For Each sheetName In workflow
        If sheetName <> name Then
            ThisWorkbook.Worksheets(sheetName).Visible = xlSheetVeryHidden
        End If
    Next sheetName
End Sub

' ---------------------------------------------------------------- tiny JSON
' Purpose-built for the two files we read, whose shapes we control -- not a
' general parser.

Private Function JsonUnescape(ByVal s As String) As String
    s = Replace(s, "\""", """")
    s = Replace(s, "\\", "\")
    s = Replace(s, "\n", vbLf)
    s = Replace(s, "\r", vbCr)
    s = Replace(s, "\t", vbTab)
    JsonUnescape = s
End Function

''' Raw (still-escaped) string value for "key" starting the search at [from].
Private Function JsonRawString(ByVal json As String, ByVal key As String, _
                               Optional ByVal from As Long = 1) As String
    Dim p As Long, q1 As Long, q2 As Long
    p = InStr(from, json, """" & key & """")
    If p = 0 Then Exit Function
    p = InStr(p + Len(key) + 2, json, ":")
    If p = 0 Then Exit Function
    q1 = InStr(p, json, """")
    If q1 = 0 Then Exit Function
    q2 = q1 + 1
    Do While q2 <= Len(json)
        If Mid$(json, q2, 1) = "\" Then
            q2 = q2 + 2
        ElseIf Mid$(json, q2, 1) = """" Then
            Exit Do
        Else
            q2 = q2 + 1
        End If
    Loop
    If q2 > Len(json) Then Exit Function
    JsonRawString = Mid$(json, q1 + 1, q2 - q1 - 1)
End Function

Private Function JsonString(ByVal json As String, ByVal key As String, _
                            Optional ByVal from As Long = 1) As String
    JsonString = JsonUnescape(JsonRawString(json, key, from))
End Function

' ---------------------------------------------------------------- sign in

Public Sub Login()
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_LOGIN)
    ws.Range("B9").Value = ""

    Dim username As String, password As String
    username = Trim$(CStr(ws.Range("C4").Value))
    password = CStr(ws.Range("C5").Value)
    If username = "" Then
        ws.Range("B9").Value = "Enter your username."
        Exit Sub
    End If

    Dim prefsFile As String
    prefsFile = mod_Paths.PrefsPath()
    If prefsFile = "" Then
        ws.Range("B9").Value = "Cannot find the app's credentials file. " & _
            "Open the desktop app once on this PC, or set the path on the Settings sheet."
        Exit Sub
    End If

    Dim prefs As String
    prefs = mod_Paths.ReadAllText(prefsFile)

    ' shared_preferences stores each value under a "flutter."-prefixed key,
    ' and the users map is itself a JSON string, so it comes back escaped.
    Dim usersJson As String
    usersJson = JsonString(prefs, "flutter.local_users_v1")
    If usersJson = "" Then usersJson = JsonString(prefs, "local_users_v1")
    If usersJson = "" Then
        ws.Range("B9").Value = "No accounts found. Create a user in the desktop app first."
        Exit Sub
    End If

    Dim at As Long
    at = InStr(usersJson, """" & username & """")
    If at = 0 Then
        ws.Range("B9").Value = "Invalid username or password."
        Exit Sub
    End If

    Dim storedHash As String, role As String
    storedHash = JsonString(usersJson, "hash", at)
    role = JsonString(usersJson, "role", at)

    Dim typed As String
    typed = mod_Crypto.Sha256Hex(password)
    If typed = "" Then
        ws.Range("B9").Value = "Could not hash the password on this PC (bcrypt unavailable)."
        Exit Sub
    End If
    If LCase$(storedHash) <> LCase$(typed) Then
        ws.Range("B9").Value = "Invalid username or password."
        Exit Sub
    End If

    mUser = username
    mRole = IIf(role = "", "user", role)
    ws.Range("C5").Value = ""

    If Not EnsureDb() Then Exit Sub
    ApplyBranding
    RefreshDashboard
    ShowOnly SH_DASH
End Sub

Public Sub Logout()
    mod_SQLite.SQL_Close
    mUser = ""
    mRole = ""
    mLoadedInvoiceId = 0
    ClearSensitiveData
    ShowOnly SH_LOGIN
End Sub

' ---------------------------------------------------------------- privacy
'
' A copy of this workbook is, in practice, the one thing that does end up
' shared between machines -- e.g. everyone's Excel signed into the same
' company account, saving to the same OneDrive. The database never follows
' it (mod_Paths always resolves to whatever PC is running Excel right now),
' but these two sheets get real customer names, vehicles and amounts written
' into their cells by RefreshDashboard/SaveQuotation, and Excel happily saves
' whatever was last on screen as part of the file. Nothing used to clear that
' before the file could be saved and handed to the next machine.

''' Wipes every cell Login/RefreshDashboard/NewQuotation/SaveQuotation ever
''' wrote a customer name, vehicle, or amount into.
Public Sub ClearSensitiveData()
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_DASH)
    ws.Range("A8:H399").ClearContents
    ws.Range("B4").ClearContents             ' "Signed in as"

    With ThisWorkbook.Worksheets(SH_QUOTE)
        .Range("B5:B7").ClearContents        ' customer
        .Range("B10:B14").ClearContents      ' vehicle text
        .Range("E10:E14").ClearContents      ' engine..CIF
        .Range("B18:B21").ClearContents      ' first installment USD
        .Range("D27:D29").ClearContents      ' second installment
    End With
End Sub

''' Called from ThisWorkbook's Workbook_BeforeClose (see README setup step
''' 4). Belt-and-braces alongside Logout: this is what catches the X button,
''' a crash-recovery reopen, or OneDrive's own AutoSave firing while someone
''' is still signed in and never got to click Logout at all.
Public Sub WorkbookClosing()
    ClearSensitiveData
End Sub

Private Function EnsureDb() As Boolean
    If mod_SQLite.SQL_IsOpen() Then
        EnsureDb = True
        Exit Function
    End If
    Dim path As String
    path = mod_Paths.DatabasePath()
    If path = "" Then
        MsgBox "Cannot find sales_system.db." & vbCrLf & vbCrLf & _
               "Run the Car Sales System desktop app once on this PC so it creates " & _
               "the database, or type the full path on the Settings sheet.", _
               vbExclamation, "Database not found"
        EnsureDb = False
        Exit Function
    End If
    EnsureDb = mod_SQLite.SQL_Open(path)
End Function

' ---------------------------------------------------------------- branding

Private Sub ApplyBranding()
    Dim json As String
    json = mod_Paths.ReadAllText(mod_Paths.ProfilePath())

    Dim company As String, tagline As String
    company = JsonString(json, "companyName")
    tagline = JsonString(json, "tagline")
    If company = "" Then company = "Car Sales System"

    With ThisWorkbook.Worksheets(SH_DASH)
        .Range("A1").Value = company
        .Range("A2").Value = tagline
        .Range("B4").Value = mUser & IIf(mRole = "", "", " (" & mRole & ")")
    End With
    ThisWorkbook.Worksheets(SH_QUOTE).Range("A1").Value = "QUOTATION  -  " & company

    If json = "" Then Exit Sub
    With ThisWorkbook.Worksheets(SH_QUOTE)
        .Range("B35").Value = JsonString(json, "payee")
        .Range("B36").Value = JsonString(json, "bankName")
        .Range("B37").Value = JsonString(json, "bankAddress")
        .Range("B38").Value = JsonString(json, "swiftCode")
        .Range("B39").Value = JsonString(json, "accountNumberUgx")
        .Range("B40").Value = JsonString(json, "accountNumberUsd")
    End With
End Sub

' ---------------------------------------------------------------- dashboard

Public Sub RefreshDashboard()
    If Not EnsureDb() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_DASH)
    ws.Range("A8:H399").ClearContents

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT i.invoiceNumber, i.invoiceDate, c.name, " & _
        "  TRIM(COALESCE(i.vehicleMake,'') || ' ' || COALESCE(i.vehicleModel,'')), " & _
        "  i.vehicleYear, i.taxesURA, i.totalAmount, i.status " & _
        "FROM invoices i LEFT JOIN customers c ON c.id = i.customerId " & _
        "WHERE i.invoiceType = 'quotation' " & _
        "ORDER BY i.id DESC LIMIT 300", cols)

    If UBound(rows, 1) < LBound(rows, 1) Then Exit Sub

    Dim r As Long, c As Long
    For r = LBound(rows, 1) To UBound(rows, 1)
        For c = 1 To 8
            If c = 5 Or c = 6 Or c = 7 Then
                ws.Cells(7 + r, c).Value = Val(rows(r, c))
            ElseIf c = 8 Then
                ws.Cells(7 + r, c).Value = IIf(Val(rows(r, c)) = 0, "Draft", "Sent")
            Else
                ws.Cells(7 + r, c).Value = rows(r, c)
            End If
        Next c
    Next r
End Sub

' ---------------------------------------------------------------- quotation

Public Sub NewQuotation()
    If Not EnsureDb() Then Exit Sub
    mLoadedInvoiceId = 0
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_QUOTE)

    ws.Range("B5:B7").ClearContents          ' customer
    ws.Range("B10:B14").ClearContents        ' vehicle text
    ws.Range("E10:E14").ClearContents        ' engine..CIF
    ws.Range("B18:B21").ClearContents        ' first installment USD
    ws.Range("E2").Value = Date

    ' Sensible starting values, same defaults as the desktop form.
    Dim rate As Double
    rate = Val(ThisWorkbook.Worksheets(SH_DASH).Range("F4").Value)
    If rate <= 0 Then rate = 3834.56
    ws.Range("E3").Value = rate
    ws.Range("E13").Value = "Car"
    ws.Range("B21").Value = 40               ' TT charges, USD
    ws.Range("D27").Value = 714300           ' number plates
    ws.Range("D28").Value = 0                ' 3rd party insurance
    ws.Range("D29").Value = 400000           ' agent fees

    ShowOnly SH_QUOTE
    ws.Range("B5").Select
End Sub

''' INV-DDMM-NNNNN, matching InvoiceService.generateInvoiceNumber().
Private Function NextInvoiceNumber() As String
    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT invoiceNumber FROM invoices WHERE invoiceNumber LIKE 'INV-%'", cols)

    Dim maxSeq As Long, r As Long, num As String, tailPart As String
    maxSeq = 0
    If UBound(rows, 1) >= LBound(rows, 1) Then
        For r = LBound(rows, 1) To UBound(rows, 1)
            num = CStr(rows(r, 1))
            ' Expect INV-####-#####
            If Len(num) = 14 Then
                tailPart = Mid$(num, 10, 5)
                If IsNumeric(tailPart) Then
                    If CLng(tailPart) > maxSeq Then maxSeq = CLng(tailPart)
                End If
            End If
        Next r
    End If
    NextInvoiceNumber = "INV-" & Format(Now, "ddmm") & "-" & Format(maxSeq + 1, "00000")
End Function

''' Finds a customer by name (case-insensitive), creating one if needed.
Private Function EnsureCustomer(ByVal name As String, ByVal phone As String, _
                                ByVal email As String) As Long
    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT id FROM customers WHERE LOWER(name) = LOWER(?) LIMIT 1", cols, Array(name))
    If UBound(rows, 1) >= LBound(rows, 1) Then
        EnsureCustomer = CLng(Val(rows(1, 1)))
        Exit Function
    End If

    ' customers.email is UNIQUE and NOT NULL, so synthesise one when blank.
    If Trim$(email) = "" Then
        email = "no-email-" & Format(Now, "yyyymmddhhnnss") & "@local"
    End If

    Dim stamp As String
    stamp = Format(Now, "yyyy-mm-dd\Thh:nn:ss")
    If Not mod_SQLite.SQL_Exec( _
        "INSERT INTO customers (name, email, phone, createdAt, updatedAt) " & _
        "VALUES (?, ?, ?, ?, ?)", Array(name, email, phone, stamp, stamp)) Then
        EnsureCustomer = 0
        Exit Function
    End If
    EnsureCustomer = CLng(mod_SQLite.SQL_LastInsertId())
End Function

Public Sub SaveQuotation()
    If Not EnsureDb() Then Exit Sub
    Dim ws As Worksheet, tx As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_QUOTE)
    Set tx = ThisWorkbook.Worksheets(SH_TAX)

    Dim customerName As String
    customerName = Trim$(CStr(ws.Range("B5").Value))
    If customerName = "" Then
        MsgBox "Enter the customer name before saving.", vbExclamation
        ws.Range("B5").Select
        Exit Sub
    End If
    If Val(ws.Range("E14").Value) <= 0 Then
        MsgBox "Enter the vehicle's CIF (USD) before saving.", vbExclamation
        ws.Range("E14").Select
        Exit Sub
    End If

    ' Make sure the sheet's formulas reflect the latest inputs before we
    ' read the totals back out -- what we save must equal what's on screen.
    Application.Calculate

    Dim customerId As Long
    customerId = EnsureCustomer(customerName, _
                                CStr(ws.Range("B6").Value), _
                                CStr(ws.Range("B7").Value))
    If customerId = 0 Then
        MsgBox "Could not create the customer record.", vbCritical
        Exit Sub
    End If

    Dim taxes As Double, firstUgx As Double, secondUgx As Double, total As Double
    taxes = Val(tx.Range("B22").Value)
    firstUgx = Val(ws.Range("D22").Value)
    secondUgx = Val(ws.Range("D30").Value)
    total = Val(ws.Range("D32").Value)

    Dim stamp As String, invDate As String
    stamp = Format(Now, "yyyy-mm-dd\Thh:nn:ss")
    If IsDate(ws.Range("E2").Value) Then
        invDate = Format(ws.Range("E2").Value, "yyyy-mm-dd\Thh:nn:ss")
    Else
        invDate = stamp
    End If

    Dim notes As String
    notes = "Created in the Excel pilot by " & mUser & "." & vbLf & _
            "Vehicle class: " & CStr(ws.Range("E13").Value) & vbLf & _
            "Customs value (UGX): " & Format(Val(tx.Range("B10").Value), "#,##0") & vbLf & _
            "Import duty: " & Format(Val(tx.Range("B13").Value), "#,##0") & vbLf & _
            "VAT: " & Format(Val(tx.Range("B14").Value), "#,##0") & vbLf & _
            "WHT: " & Format(Val(tx.Range("B15").Value), "#,##0") & vbLf & _
            "Environmental levy: " & Format(Val(tx.Range("B16").Value), "#,##0") & vbLf & _
            "Infrastructure levy: " & Format(Val(tx.Range("B17").Value), "#,##0")

    Dim ok As Boolean
    If mLoadedInvoiceId > 0 Then
        ok = mod_SQLite.SQL_Exec( _
            "UPDATE invoices SET customerId=?, invoiceDate=?, stockNo=?, vehicleMake=?, " & _
            "vehicleModel=?, vehicleYear=?, chassisNo=?, engineSize=?, fuelType=?, color=?, " & _
            "carPriceUSD=?, exchangeRate=?, firstInstallmentUGX=?, taxesURA=?, " & _
            "numberPlatesFee=?, thirdPartyInsurance=?, agencyFees=?, secondInstallmentUGX=?, " & _
            "subtotal=?, totalAmount=?, balanceAmount=?, notes=?, updatedAt=? WHERE id=?", _
            Array(customerId, invDate, _
                  CStr(ws.Range("B10").Value), CStr(ws.Range("B11").Value), _
                  CStr(ws.Range("B12").Value), CLng(Val(ws.Range("E12").Value)), _
                  CStr(ws.Range("B13").Value), CStr(ws.Range("E10").Value), _
                  CStr(ws.Range("E11").Value), CStr(ws.Range("B14").Value), _
                  Val(ws.Range("E14").Value), Val(ws.Range("E3").Value), _
                  firstUgx, taxes, _
                  Val(ws.Range("D27").Value), Val(ws.Range("D28").Value), _
                  Val(ws.Range("D29").Value), secondUgx, _
                  total, total, total, notes, stamp, mLoadedInvoiceId))
        If ok Then MsgBox "Quotation updated.", vbInformation
    Else
        Dim invNo As String
        invNo = NextInvoiceNumber()
        ok = mod_SQLite.SQL_Exec( _
            "INSERT INTO invoices (invoiceNumber, invoiceType, customerId, invoiceDate, " & _
            "dueDate, status, stockNo, vehicleMake, vehicleModel, vehicleYear, chassisNo, " & _
            "engineSize, fuelType, color, carPriceUSD, exchangeRate, firstInstallmentUGX, " & _
            "taxesURA, numberPlatesFee, thirdPartyInsurance, agencyFees, secondInstallmentUGX, " & _
            "subtotal, totalAmount, balanceAmount, notes, isFinalized, createdAt, updatedAt) " & _
            "VALUES (?, 'quotation', ?, ?, ?, 0, " & _
            "?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, " & _
            "0, ?, ?)", _
            Array(invNo, customerId, invDate, invDate, _
                  CStr(ws.Range("B10").Value), CStr(ws.Range("B11").Value), _
                  CStr(ws.Range("B12").Value), CLng(Val(ws.Range("E12").Value)), _
                  CStr(ws.Range("B13").Value), CStr(ws.Range("E10").Value), _
                  CStr(ws.Range("E11").Value), CStr(ws.Range("B14").Value), _
                  Val(ws.Range("E14").Value), Val(ws.Range("E3").Value), _
                  firstUgx, taxes, _
                  Val(ws.Range("D27").Value), Val(ws.Range("D28").Value), _
                  Val(ws.Range("D29").Value), secondUgx, _
                  total, total, total, notes, stamp, stamp))
        If ok Then
            mLoadedInvoiceId = CLng(mod_SQLite.SQL_LastInsertId())
            MsgBox "Quotation " & invNo & " saved.", vbInformation
        End If
    End If

    If ok Then
        RefreshDashboard
        ShowOnly SH_DASH
    End If
End Sub

''' Opens the quotation on the Dashboard row the cursor is sitting on.
Public Sub OpenSelectedQuotation()
    If Not EnsureDb() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_DASH)

    Dim row As Long
    row = ActiveCell.row
    If ws.name <> ActiveSheet.name Or row < 8 Then
        MsgBox "Click any cell on the quotation's row first, then press Open.", vbInformation
        Exit Sub
    End If
    Dim invNo As String
    invNo = Trim$(CStr(ws.Cells(row, 1).Value))
    If invNo = "" Then
        MsgBox "That row is empty.", vbInformation
        Exit Sub
    End If

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT i.id, c.name, c.phone, c.email, i.stockNo, i.vehicleMake, i.vehicleModel, " & _
        "  i.chassisNo, i.color, i.engineSize, i.fuelType, i.vehicleYear, i.carPriceUSD, " & _
        "  i.exchangeRate, i.numberPlatesFee, i.thirdPartyInsurance, i.agencyFees, " & _
        "  i.invoiceDate " & _
        "FROM invoices i LEFT JOIN customers c ON c.id = i.customerId " & _
        "WHERE i.invoiceNumber = ? LIMIT 1", cols, Array(invNo))
    If UBound(rows, 1) < LBound(rows, 1) Then
        MsgBox "Could not load " & invNo & ".", vbExclamation
        Exit Sub
    End If

    Dim q As Worksheet
    Set q = ThisWorkbook.Worksheets(SH_QUOTE)
    mLoadedInvoiceId = CLng(Val(rows(1, 1)))

    q.Range("B5").Value = rows(1, 2)
    q.Range("B6").Value = rows(1, 3)
    q.Range("B7").Value = rows(1, 4)
    q.Range("B10").Value = rows(1, 5)
    q.Range("B11").Value = rows(1, 6)
    q.Range("B12").Value = rows(1, 7)
    q.Range("B13").Value = rows(1, 8)
    q.Range("B14").Value = rows(1, 9)
    q.Range("E10").Value = rows(1, 10)
    q.Range("E11").Value = rows(1, 11)
    q.Range("E12").Value = Val(rows(1, 12))
    q.Range("E14").Value = Val(rows(1, 13))
    q.Range("E3").Value = Val(rows(1, 14))
    q.Range("D27").Value = Val(rows(1, 15))
    q.Range("D28").Value = Val(rows(1, 16))
    q.Range("D29").Value = Val(rows(1, 17))
    If Len(CStr(rows(1, 18))) >= 10 Then
        q.Range("E2").Value = CDate(Left$(CStr(rows(1, 18)), 10))
    End If

    ShowOnly SH_QUOTE
End Sub

Public Sub BackToDashboard()
    RefreshDashboard
    ShowOnly SH_DASH
End Sub

Public Sub OpenTaxBreakdown()
    ThisWorkbook.Worksheets(SH_TAX).Visible = xlSheetVisible
    ThisWorkbook.Worksheets(SH_TAX).Activate
End Sub

Public Sub BackToQuotation()
    ShowOnly SH_QUOTE
End Sub

Public Sub OpenSettings()
    ThisWorkbook.Worksheets(SH_SETTINGS).Visible = xlSheetVisible
    mod_Paths.ResetPathCache
    mod_Paths.ShowResolvedPaths
    ThisWorkbook.Worksheets(SH_SETTINGS).Activate
End Sub

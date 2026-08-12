Attribute VB_Name = "mod_App"
Option Explicit

' ============================================================================
' Main application logic for the Excel pilot -- wires the Login, Dashboard,
' TruckEntry, and History sheets to the same produce_system.db SQLite
' database and company profile the Flutter app uses. See ReadMe sheet /
' excel_pos/produce_system/README.md for setup.
' ============================================================================

Private mDbFolder As String   ' folder containing produce_system.db
Private mCurrentTruckId As Long
Private mSessionUsername As String
Private mSessionRole As String

Private Const SHEET_LOGIN As String = "Login"
Private Const SHEET_DASHBOARD As String = "Dashboard"
Private Const SHEET_TRUCK As String = "TruckEntry"
Private Const SHEET_HISTORY As String = "History"

' -- Call this once, e.g. from ThisWorkbook's Workbook_Open (see README) ----
Public Sub WorkbookOpen()
    ShowOnlySheet SHEET_LOGIN
End Sub

Private Sub ShowOnlySheet(ByVal name As String)
    Dim ws As Worksheet
    For Each ws In ThisWorkbook.Worksheets
        If ws.name = "ReadMe" Then
            ' leave ReadMe visible-on-demand but not the active sheet
        ElseIf ws.name = name Then
            ws.Visible = xlSheetVisible
        Else
            ws.Visible = xlSheetHidden
        End If
    Next ws
    ThisWorkbook.Worksheets(name).Activate
End Sub

' -- Database location -------------------------------------------------------
' Mirrors path_provider's getApplicationSupportDirectory() on Windows, which
' Flutter resolves (via the win32 API) to a folder under %APPDATA% named
' after the app. We try the most likely folder names produce_system's
' Windows build would use, then fall back to whatever's typed into
' Dashboard!B2.
Public Function FindDatabasePath() As String
    Dim overrideCell As String
    On Error Resume Next
    overrideCell = Trim(ThisWorkbook.Worksheets(SHEET_DASHBOARD).Range("B2").Value)
    On Error GoTo 0
    If overrideCell <> "" And Dir(overrideCell) <> "" Then
        mDbFolder = Left$(overrideCell, InStrRev(overrideCell, "\") - 1)
        FindDatabasePath = overrideCell
        Exit Function
    End If

    Dim appData As String
    appData = Environ$("LOCALAPPDATA")
    Dim candidates(3) As String
    candidates(0) = appData & "\produce_system\produce_system.db"
    candidates(1) = appData & "\com.theye\produce_system\produce_system.db"
    candidates(2) = Environ$("APPDATA") & "\produce_system\produce_system.db"
    candidates(3) = appData & "\produce_system\Roaming\produce_system.db"

    Dim i As Integer
    For i = 0 To UBound(candidates)
        If Dir(candidates(i)) <> "" Then
            mDbFolder = Left$(candidates(i), InStrRev(candidates(i), "\") - 1)
            FindDatabasePath = candidates(i)
            Exit Function
        End If
    Next i

    FindDatabasePath = ""
End Function

Private Function EnsureConnected() As Boolean
    If mod_SQLite.SQL_IsOpen() Then
        EnsureConnected = True
        Exit Function
    End If
    Dim path As String
    path = FindDatabasePath()
    If path = "" Then
        MsgBox "Could not find produce_system.db automatically." & vbCrLf & _
               "Open the produce_system app at least once on this machine so it " & _
               "creates the database, or type the full path into Dashboard!B2.", _
               vbExclamation, "Database not found"
        EnsureConnected = False
        Exit Function
    End If
    EnsureConnected = mod_SQLite.SQL_Open(path)
    If EnsureConnected Then mod_Branding.LoadBranding mDbFolder
End Function

' -- Login --------------------------------------------------------------------
Public Sub Login()
    If Not EnsureConnected() Then Exit Sub

    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SHEET_LOGIN)
    Dim username As String, password As String
    username = Trim(ws.Range("B3").Value)
    password = ws.Range("B4").Value

    Dim cols() As String
    Dim rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT id, username, role, password_plain FROM accounts WHERE username = ? AND active = 1", _
        cols, Array(username))

    If UBound(rows, 1) < LBound(rows, 1) Then
        ws.Range("B8").Value = "No such user, or account is inactive."
        Exit Sub
    End If
    If CStr(rows(1, 4)) <> password Then
        ws.Range("B8").Value = "Wrong password."
        Exit Sub
    End If

    mSessionUsername = CStr(rows(1, 2))
    mSessionRole = CStr(rows(1, 3))
    ws.Range("B8").Value = ""
    ws.Range("B4").Value = ""

    RefreshDashboard
    ShowOnlySheet SHEET_DASHBOARD
End Sub

' -- Dashboard ------------------------------------------------------------
Public Sub RefreshDashboard()
    If Not EnsureConnected() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SHEET_DASHBOARD)

    ws.Range("A1").Value = IIf(mod_Branding.CompanyName <> "", mod_Branding.CompanyName, "{Company Name}")
    ws.Range("B3").Value = mSessionUsername & " (" & mSessionRole & ")"
    mod_Branding.PlaceLogo ws, "G1"

    ' Clear previous rows below the header (row 11), keep a generous window.
    ws.Range("A12:H500").ClearContents

    Dim cols() As String
    Dim rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT id, kind, truck_plate, seller, buyer, commodity, started_at, operator " & _
        "FROM trucks WHERE status = 'open' ORDER BY started_at DESC", cols)

    If UBound(rows, 1) >= LBound(rows, 1) Then
        Dim r As Long, c As Long
        For r = LBound(rows, 1) To UBound(rows, 1)
            For c = LBound(rows, 2) To UBound(rows, 2)
                ws.Cells(11 + r, c).Value = rows(r, c)
            Next c
        Next r
    End If
End Sub

Public Sub NewTruck_Offloading()
    NewTruck "offloading"
End Sub

Public Sub NewTruck_Onloading()
    NewTruck "onloading"
End Sub

Private Sub NewTruck(ByVal kind As String)
    If Not EnsureConnected() Then Exit Sub

    Dim plate As String, seller As String, buyer As String, commodity As String
    plate = InputBox("Truck plate:", "New " & kind & " truck")
    If Trim(plate) = "" Then Exit Sub
    seller = InputBox("Seller:", "New " & kind & " truck")
    If Trim(seller) = "" Then Exit Sub
    buyer = InputBox("Buyer:", "New " & kind & " truck")
    If Trim(buyer) = "" Then Exit Sub
    commodity = InputBox("Commodity (optional):", "New " & kind & " truck")

    mod_SQLite.SQL_Exec _
        "INSERT INTO trucks (kind, truck_plate, seller, buyer, commodity, operator, started_at) " & _
        "VALUES (?, ?, ?, ?, ?, ?, ?)", _
        Array(kind, UCase$(Trim(plate)), Trim(seller), Trim(buyer), Trim(commodity), _
              mSessionUsername, Format(Now, "yyyy-mm-ddThh:mm:ss"))

    Dim newId As Long
    newId = CLng(mod_SQLite.SQL_LastInsertId())

    mod_SQLite.SQL_Exec _
        "INSERT INTO audit_log (at, operator, action, details) VALUES (?, ?, ?, ?)", _
        Array(Format(Now, "yyyy-mm-ddThh:mm:ss"), mSessionUsername, "truck_open", kind & " " & plate)

    OpenTruckEntry newId
    RefreshDashboard
End Sub

' -- Truck entry --------------------------------------------------------------
Public Sub OpenTruckEntry(ByVal truckId As Long)
    If Not EnsureConnected() Then Exit Sub
    mCurrentTruckId = truckId
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SHEET_TRUCK)

    Dim cols() As String
    Dim rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT kind, truck_plate, seller, buyer, commodity, buying_price_per_kg, status " & _
        "FROM trucks WHERE id = ?", cols, Array(truckId))
    If UBound(rows, 1) < LBound(rows, 1) Then
        MsgBox "Truck not found.", vbExclamation
        Exit Sub
    End If

    ws.Range("B2").Value = truckId
    ws.Range("B3").Value = UCase$(CStr(rows(1, 1))) & " - " & rows(1, 2) & " - " & rows(1, 3) & " -> " & rows(1, 4)
    ws.Range("B4").Value = rows(1, 5)
    If CDbl(rows(1, 6)) > 0 Then ws.Range("E2").Value = CDbl(rows(1, 6))
    ws.Range("E4").Value = mod_Branding.BagThresholdKg
    ws.Range("E5").Value = mod_Branding.PayBelowThreshold
    ws.Range("F5").Value = mod_Branding.PayAtOrAboveThreshold

    ws.Range("B10:B209").ClearContents
    Dim wrows As Variant
    Dim wcols() As String
    wrows = mod_SQLite.SQL_Query( _
        "SELECT kg FROM bag_weights WHERE truck_id = ? ORDER BY position", wcols, Array(truckId))
    If UBound(wrows, 1) >= LBound(wrows, 1) Then
        Dim i As Long
        For i = LBound(wrows, 1) To UBound(wrows, 1)
            ws.Cells(9 + i, 2).Value = CDbl(wrows(i, 1))
        Next i
    End If

    ws.Range("B6").Value = ""
    ShowOnlySheet SHEET_TRUCK
End Sub

Public Sub AddBagWeight()
    If mCurrentTruckId = 0 Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SHEET_TRUCK)
    Dim kg As Double
    If Not IsNumeric(ws.Range("B6").Value) Then Exit Sub
    kg = CDbl(ws.Range("B6").Value)
    If kg <= 0 Then Exit Sub

    Dim nextPos As Long
    nextPos = Application.WorksheetFunction.CountA(ws.Range("B10:B209"))

    mod_SQLite.SQL_Exec _
        "INSERT INTO bag_weights (truck_id, position, kg) VALUES (?, ?, ?)", _
        Array(mCurrentTruckId, nextPos, kg)

    ws.Cells(10 + nextPos, 2).Value = kg
    ws.Range("B6").Value = ""
    ws.Range("B6").Select
End Sub

Public Sub RemoveLastWeight()
    If mCurrentTruckId = 0 Then Exit Sub
    mod_SQLite.SQL_Exec _
        "DELETE FROM bag_weights WHERE truck_id = ? AND position = " & _
        "(SELECT MAX(position) FROM bag_weights WHERE truck_id = ?)", _
        Array(mCurrentTruckId, mCurrentTruckId)
    OpenTruckEntry mCurrentTruckId
End Sub

Public Sub RegisterTruck()
    If mCurrentTruckId = 0 Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SHEET_TRUCK)

    If Application.WorksheetFunction.CountA(ws.Range("B10:B209")) = 0 Then
        MsgBox "Record at least one bag before registering.", vbExclamation
        Exit Sub
    End If

    Dim price As Double
    price = 0
    If IsNumeric(ws.Range("E2").Value) Then price = CDbl(ws.Range("E2").Value)

    mod_SQLite.SQL_Exec "UPDATE trucks SET buying_price_per_kg = ? WHERE id = ?", _
        Array(price, mCurrentTruckId)
    mod_SQLite.SQL_Exec _
        "UPDATE trucks SET status = 'registered', registered_at = ? WHERE id = ?", _
        Array(Format(Now, "yyyy-mm-ddThh:mm:ss"), mCurrentTruckId)
    mod_SQLite.SQL_Exec _
        "INSERT INTO audit_log (at, operator, action, details) VALUES (?, ?, ?, ?)", _
        Array(Format(Now, "yyyy-mm-ddThh:mm:ss"), mSessionUsername, "truck_registered", _
              "Truck #" & mCurrentTruckId)

    MsgBox "Truck registered and saved.", vbInformation
    mCurrentTruckId = 0
    RefreshDashboard
    ShowOnlySheet SHEET_DASHBOARD
End Sub

' -- History --------------------------------------------------------------------
Public Sub RefreshHistory()
    If Not EnsureConnected() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SHEET_HISTORY)
    ws.Range("A6:H1000").ClearContents

    Dim cols() As String
    Dim rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT t.id, t.kind, t.truck_plate, t.seller, t.buyer, " & _
        "COUNT(b.id) bags, COALESCE(SUM(b.kg),0) kg, t.registered_at " & _
        "FROM trucks t LEFT JOIN bag_weights b ON b.truck_id = t.id " & _
        "WHERE t.status = 'registered' GROUP BY t.id ORDER BY t.registered_at DESC", cols)

    If UBound(rows, 1) >= LBound(rows, 1) Then
        Dim r As Long, c As Long
        For r = LBound(rows, 1) To UBound(rows, 1)
            For c = LBound(rows, 2) To UBound(rows, 2)
                ws.Cells(5 + r, c).Value = rows(r, c)
            Next c
        Next r
    End If
    ShowOnlySheet SHEET_HISTORY
End Sub

Public Sub GoToHistory()
    RefreshHistory
End Sub

Public Sub Logout()
    mod_SQLite.SQL_Close
    mSessionUsername = ""
    mSessionRole = ""
    mCurrentTruckId = 0
    ShowOnlySheet SHEET_LOGIN
End Sub

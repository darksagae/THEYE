Attribute VB_Name = "mod_Setup"
Option Explicit

' ============================================================================
' Run this ONCE, after importing mod_SQLite / mod_Branding / mod_App and
' wiring ThisWorkbook's Workbook_Open (see README step 5), to create and
' wire up every button on Login/Dashboard/TruckEntry/History automatically
' -- no manual "Insert > Button > draw > assign macro" needed.
'
' HOW TO RUN IT: in the VBA editor, click anywhere inside this
' CreateAllButtons sub below, then press F5 (or Run > Run Sub). Safe to
' run more than once -- it removes any buttons it previously created
' before recreating them.
' ============================================================================

Private Sub AddButton(ByVal sheetName As String, ByVal anchorCell As String, _
                       ByVal buttonName As String, ByVal caption As String, ByVal macroName As String)
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(sheetName)

    ' Remove a previous run's copy of this button, if any, so re-running
    ' this sub doesn't stack duplicates.
    On Error Resume Next
    ws.Buttons(buttonName).Delete
    On Error GoTo 0

    Dim rng As Range
    Set rng = ws.Range(anchorCell)

    Dim btn As Button
    Set btn = ws.Buttons.Add(rng.Left, rng.Top, 130, 24)
    btn.name = buttonName
    btn.caption = caption
    btn.OnAction = macroName
    btn.Font.Size = 10
End Sub

Public Sub CreateAllButtons()
    Dim wasVisible As Object
    Dim ws As Worksheet

    ' Buttons.Add requires the sheet to be visible while it's placed; make
    ' every sheet temporarily visible, then restore mod_App's normal
    ' Login-only startup state at the end.
    For Each ws In ThisWorkbook.Worksheets
        ws.Visible = xlSheetVisible
    Next ws

    ' -- Login --------------------------------------------------------------
    AddButton "Login", "B6", "BtnLogin", "Login", "mod_App.Login"

    ' -- Dashboard ------------------------------------------------------------
    AddButton "Dashboard", "C5", "BtnNewOffload", "New Offloading Truck", "mod_App.NewTruck_Offloading"
    AddButton "Dashboard", "C6", "BtnNewOnload", "New Onloading Truck", "mod_App.NewTruck_Onloading"
    AddButton "Dashboard", "C7", "BtnDashRefresh", "Refresh", "mod_App.RefreshDashboard"
    AddButton "Dashboard", "C8", "BtnViewHistory", "View History", "mod_App.GoToHistory"

    ' -- TruckEntry -----------------------------------------------------------
    AddButton "TruckEntry", "C6", "BtnAddWeight", "Add Weight", "mod_App.AddBagWeight"
    AddButton "TruckEntry", "D6", "BtnRemoveLast", "Remove Last", "mod_App.RemoveLastWeight"
    AddButton "TruckEntry", "B215", "BtnRegisterTruck", "Register Truck", "mod_App.RegisterTruck"

    ' -- History --------------------------------------------------------------
    AddButton "History", "C3", "BtnHistoryRefresh", "Refresh", "mod_App.RefreshHistory"

    MsgBox "All buttons created. Save the workbook now (Ctrl+S), then close and " & _
           "reopen it so Workbook_Open puts you on the Login sheet.", vbInformation, "Setup complete"

    ' Leave sheet visibility to mod_App.WorkbookOpen's normal logic on next open.
End Sub

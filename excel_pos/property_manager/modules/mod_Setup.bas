Attribute VB_Name = "mod_Setup"
Option Explicit

' Run CreateAllButtons ONCE after importing the other modules: click inside
' it and press F5. Safe to re-run; it removes its own buttons first.

Private Const BTN_W As Single = 128
Private Const BTN_H As Single = 24
Private Const BTN_GAP As Single = 6

Private Sub AddButtonAt(ByVal ws As Worksheet, ByVal x As Single, ByVal y As Single, _
                        ByVal nm As String, ByVal caption As String, ByVal macro As String)
    On Error Resume Next
    ws.Buttons(nm).Delete
    On Error GoTo 0
    Dim b As Button
    Set b = ws.Buttons.Add(x, y, BTN_W, BTN_H)
    b.name = nm
    b.caption = caption
    b.OnAction = macro
    b.Font.name = "Calibri"
    b.Font.Size = 10
End Sub

Private Sub AddRow(ByVal sheetName As String, ByVal anchor As String, _
                   ByVal names As Variant, ByVal captions As Variant, ByVal macros As Variant)
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(sheetName)
    Dim a As Range
    Set a = ws.Range(anchor)
    ws.Rows(a.row).RowHeight = BTN_H + 6
    Dim i As Long
    For i = LBound(names) To UBound(names)
        AddButtonAt ws, a.Left + (i - LBound(names)) * (BTN_W + BTN_GAP), a.Top + 2, _
                    CStr(names(i)), CStr(captions(i)), CStr(macros(i))
    Next i
End Sub

Public Sub CreateAllButtons()
    Dim ws As Worksheet
    For Each ws In ThisWorkbook.Worksheets
        ws.Visible = xlSheetVisible
    Next ws

    AddRow "Login", "B7", Array("BtnLogin"), Array("Sign in"), Array("mod_App.Login")

    AddRow "Dashboard", "A11", _
        Array("BtnDesk", "BtnG1", "BtnG2", "BtnG3", "BtnG4"), _
        Array("Rent", "Units", "Tenants", "Leases", "Maintenance"), _
        Array("mod_App.GoDesk", "mod_App.GoGrid1", "mod_App.GoGrid2", "mod_App.GoGrid3", "mod_App.GoGrid4")

    AddRow "Dashboard", "A13", _
        Array("BtnRefresh", "BtnSet", "BtnOut"), _
        Array("Refresh", "Settings", "Sign out"), _
        Array("mod_App.RefreshDashboard", "mod_App.OpenSettings", "mod_App.Logout")

    AddRow "Rent", "A5", _
        Array("BtnDeskLoad", "BtnDeskTake", "BtnDeskBack"), _
        Array("Load balances", "Take payment", "Back"), _
        Array("mod_App.RefreshDesk", "mod_App.TakePayment", "mod_App.GoDashboard")

    AddRow "Units", "A5", _
        Array("Btn1Load", "Btn1Save", "Btn1Back"), _
        Array("Reload", "Save changes", "Back"), _
        Array("mod_App.LoadGrid", "mod_App.SaveGrid", "mod_App.GoDashboard")

    AddRow "Tenants", "A5", _
        Array("Btn2Load", "Btn2Save", "Btn2Back"), _
        Array("Reload", "Save changes", "Back"), _
        Array("mod_App.LoadGrid", "mod_App.SaveGrid", "mod_App.GoDashboard")

    AddRow "Leases", "A5", _
        Array("Btn3Load", "Btn3Save", "Btn3Back"), _
        Array("Reload", "Save changes", "Back"), _
        Array("mod_App.LoadGrid", "mod_App.SaveGrid", "mod_App.GoDashboard")

    AddRow "Maintenance", "A5", _
        Array("Btn4Load", "Btn4Save", "Btn4Back"), _
        Array("Reload", "Save changes", "Back"), _
        Array("mod_App.LoadGrid", "mod_App.SaveGrid", "mod_App.GoDashboard")


    AddRow "Settings", "A13", Array("BtnSetBack"), Array("Back"), _
        Array("mod_App.GoDashboard")

    MsgBox "All buttons created." & vbCrLf & vbCrLf & _
           "Now save as .xlsm (File > Save As > Excel Macro-Enabled Workbook), " & _
           "then close and reopen.", vbInformation, "Setup complete"
End Sub

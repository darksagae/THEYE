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
        Array("BtnMarks", "BtnResults", "BtnFees", "BtnRoll", "BtnRefresh", _
              "BtnSet", "BtnOut"), _
        Array("Marks", "Results", "Fees", "Students", "Refresh", "Settings", _
              "Sign out"), _
        Array("mod_Grid.GoMarks", "mod_Grid.GoResults", "mod_App.GoFees", _
              "mod_App.GoRoll", "mod_App.RefreshDashboard", _
              "mod_App.OpenSettings", "mod_App.Logout")

    AddRow "Marks", "A5", _
        Array("BtnMkLoad", "BtnMkComp", "BtnMkSave", "BtnMkBack"), _
        Array("Load class", "Components for level", "Save marks", "Back"), _
        Array("mod_Grid.LoadMarks", "mod_Grid.RefreshComponents", _
              "mod_Grid.SaveMarks", "mod_App.GoDashboard")

    AddRow "Results", "A5", _
        Array("BtnResLoad", "BtnResBack"), _
        Array("Load class", "Back"), _
        Array("mod_Grid.LoadResults", "mod_App.GoDashboard")

    AddRow "Fees", "A5", _
        Array("BtnFeeLoad", "BtnFeeTake", "BtnFeeBack"), _
        Array("Load balances", "Take payment", "Back"), _
        Array("mod_App.RefreshFees", "mod_App.TakePayment", "mod_App.GoDashboard")

    AddRow "Students", "A5", _
        Array("BtnRollSave", "BtnRollReload", "BtnRollBack"), _
        Array("Save changes", "Reload", "Back"), _
        Array("mod_App.SaveRoll", "mod_App.RefreshRoll", "mod_App.GoDashboard")

    AddRow "Settings", "A13", Array("BtnSetBack"), Array("Back"), _
        Array("mod_App.GoDashboard")

    MsgBox "All buttons created." & vbCrLf & vbCrLf & _
           "Now save as .xlsm (File > Save As > Excel Macro-Enabled Workbook), " & _
           "then close and reopen.", vbInformation, "Setup complete"
End Sub

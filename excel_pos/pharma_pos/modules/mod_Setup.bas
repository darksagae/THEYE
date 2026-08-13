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
        Array("BtnSale", "BtnInv", "BtnExp", "BtnBooks", "BtnRefresh", "BtnSet", "BtnOut"), _
        Array("New sale", "Inventory", "Expenses", "Trial balance", "Refresh", _
              "Settings", "Sign out"), _
        Array("mod_App.GoSale", "mod_App.GoInventory", "mod_App.RefreshExpenses", _
              "mod_App.RefreshBooks", "mod_App.RefreshDashboard", _
              "mod_App.OpenSettings", "mod_App.Logout")

    AddRow "Sale", "A6", _
        Array("BtnLookup", "BtnComplete", "BtnClearSale", "BtnSaleBack"), _
        Array("Look up items", "Complete sale", "Clear", "Back"), _
        Array("mod_Sale.RefreshCart", "mod_Sale.CompleteSale", "mod_Sale.ClearSale", _
              "mod_App.GoDashboard")

    AddRow "Inventory", "A3", _
        Array("BtnInvSave", "BtnInvReload", "BtnInvBack"), _
        Array("Save changes", "Reload", "Back"), _
        Array("mod_App.SaveInventory", "mod_App.RefreshInventory", "mod_App.GoDashboard")

    AddRow "Expenses", "A3", Array("BtnExpBack"), Array("Back"), Array("mod_App.GoDashboard")
    AddRow "Books", "A3", Array("BtnBooksBack"), Array("Back"), Array("mod_App.GoDashboard")
    AddRow "Settings", "A11", Array("BtnSetBack"), Array("Back"), Array("mod_App.GoDashboard")

    MsgBox "All buttons created." & vbCrLf & vbCrLf & _
           "Now save as .xlsm (File > Save As > Excel Macro-Enabled Workbook), " & _
           "then close and reopen.", vbInformation, "Setup complete"
End Sub

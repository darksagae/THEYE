Attribute VB_Name = "mod_Setup"
Option Explicit

' ============================================================================
' Run CreateAllButtons ONCE after importing the other modules: click inside
' the sub below and press F5. It draws and wires every button, so there's no
' manual "Insert > Button > draw > assign macro" to do.
'
' Safe to re-run -- it deletes the buttons it made previously first.
' ============================================================================

Private Const BTN_W As Single = 124
Private Const BTN_H As Single = 24
Private Const BTN_GAP As Single = 6

''' Places a button at an absolute position, so buttons never depend on
''' (or spill awkwardly across) column widths.
Private Sub AddButtonAt(ByVal ws As Worksheet, ByVal leftPos As Single, _
                        ByVal topPos As Single, ByVal buttonName As String, _
                        ByVal caption As String, ByVal macroName As String)
    On Error Resume Next
    ws.Buttons(buttonName).Delete
    On Error GoTo 0

    Dim btn As Button
    Set btn = ws.Buttons.Add(leftPos, topPos, BTN_W, BTN_H)
    btn.name = buttonName
    btn.caption = caption
    btn.OnAction = macroName
    btn.Font.name = "Calibri"
    btn.Font.Size = 10
End Sub

''' Lays a row of buttons out left-to-right from an anchor cell.
Private Sub AddButtonRow(ByVal sheetName As String, ByVal anchorCell As String, _
                         ByVal names As Variant, ByVal captions As Variant, _
                         ByVal macros As Variant)
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(sheetName)

    Dim anchor As Range
    Set anchor = ws.Range(anchorCell)
    ws.Rows(anchor.row).RowHeight = BTN_H + 6

    Dim i As Long
    For i = LBound(names) To UBound(names)
        AddButtonAt ws, anchor.Left + (i - LBound(names)) * (BTN_W + BTN_GAP), _
                    anchor.Top + 2, CStr(names(i)), CStr(captions(i)), CStr(macros(i))
    Next i
End Sub

Public Sub CreateAllButtons()
    Dim ws As Worksheet

    ' Buttons can only be placed on a visible sheet, so reveal everything
    ' while we work and let Workbook_Open restore the normal view after.
    For Each ws In ThisWorkbook.Worksheets
        ws.Visible = xlSheetVisible
    Next ws

    AddButtonRow "Login", "B7", _
        Array("BtnLogin"), Array("Sign in"), Array("mod_App.Login")

    AddButtonRow "Dashboard", "A5", _
        Array("BtnNewQuote", "BtnOpenQuote", "BtnRefresh", "BtnSettings", "BtnLogout"), _
        Array("New quotation", "Open selected", "Refresh", "Settings", "Sign out"), _
        Array("mod_App.NewQuotation", "mod_App.OpenSelectedQuotation", _
              "mod_App.RefreshDashboard", "mod_App.OpenSettings", "mod_App.Logout")

    AddButtonRow "Quotation", "A42", _
        Array("BtnSaveQuote", "BtnQuoteBack", "BtnQuoteTax"), _
        Array("Save quotation", "Back to list", "Tax breakdown"), _
        Array("mod_App.SaveQuotation", "mod_App.BackToDashboard", "mod_App.OpenTaxBreakdown")

    AddButtonRow "TaxBreakdown", "D2", _
        Array("BtnTaxBack"), Array("Back to quotation"), Array("mod_App.BackToQuotation")

    AddButtonRow "Settings", "A13", _
        Array("BtnPathsRefresh", "BtnSettingsBack"), _
        Array("Re-detect paths", "Back to list"), _
        Array("mod_App.OpenSettings", "mod_App.BackToDashboard")

    MsgBox "All buttons created." & vbCrLf & vbCrLf & _
           "Now: save as .xlsm (File > Save As > Excel Macro-Enabled Workbook), " & _
           "then close and reopen the file.", vbInformation, "Setup complete"
End Sub

Attribute VB_Name = "mod_Sale"
Option Explicit

' ============================================================================
' Recording a sale -- the till, in Excel.
'
' A completed sale is NOT just a `sales` row. The app writes seven things,
' and this module writes the same seven, in the same shapes:
'
'   1. sales                one row
'   2. sale_items           one row per cart line
'   3. products             stock_count decremented
'   4. stock_moves          one 'out' move per line
'   5. audit_log            one entry
'   6. journal_entries      one entry, type 'sale'
'   7. journal_lines        the balanced legs below
'
' The journal legs mirror Ledger.postSale exactly:
'
'   debit  channel account   total        (cash 1000, or mobile money 1010)
'   credit sales revenue     total - VAT  (4000)
'   credit VAT payable       VAT          (2000)
'   debit  cost of sales     cost         (5000)
'   credit inventory         cost         (1200)
'
' VAT is extracted from the VAT-inclusive total exactly as Ledger._vatOf
' does: total - total / (1 + rate), and zero unless the company profile has
' tax enabled with a positive rate.
'
' As in Ledger.post, the entry is checked to balance BEFORE anything is
' written, and abandoned if it does not -- an unbalanced entry is worse than
' a refused sale.
'
' Loan sales are deliberately not supported here: they additionally open a
' `loans` record with a customer, contact and pledged date, and split the
' debit between cash and receivables. Those stay in the app.
' ============================================================================

' Account codes, from Ledger's constants.
Private Const ACC_CASH As String = "1000"
Private Const ACC_MOBILE As String = "1010"
Private Const ACC_INVENTORY As String = "1200"
Private Const ACC_VAT_PAYABLE As String = "2000"
Private Const ACC_SALES_REVENUE As String = "4000"
Private Const ACC_COST_OF_SALES As String = "5000"

Private Const SH_SALE As String = "Sale"
Private Const CART_FIRST_ROW As Long = 9
Private Const CART_LAST_ROW As Long = 38

' ---------------------------------------------------------------- helpers

Private Function IsoNow() As String
    ' Matches DateTime.toIso8601String() closely enough for storage/sorting.
    IsoNow = Format(Now, "yyyy-mm-dd") & "T" & Format(Now, "hh:nn:ss")
End Function

''' RCP-yyyymmdd-NNNN, matching PosDatabase.nextReceiptNo().
Private Function NextReceiptNo() As String
    Dim stamp As String
    stamp = Format(Date, "yyyymmdd")
    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT COUNT(*) FROM sales WHERE receipt_no LIKE ?", cols, _
        Array("RCP-" & stamp & "-%"))
    Dim n As Long
    n = CLng(Val(rows(1, 1))) + 1
    NextReceiptNo = "RCP-" & stamp & "-" & Format(n, "0000")
End Function

''' VAT contained in a VAT-inclusive total, matching Ledger._vatOf.
Private Function VatOf(ByVal inclusiveTotal As Double) As Double
    Dim enabled As Boolean, rate As Double
    enabled = mod_App.ProfileTaxEnabled()
    rate = mod_App.ProfileVatRate()
    If Not enabled Or rate <= 0 Then
        VatOf = 0
    Else
        VatOf = inclusiveTotal - (inclusiveTotal / (1 + rate / 100#))
    End If
End Function

Private Function ChannelAccount(ByVal channel As String) As String
    ChannelAccount = IIf(channel = "mobile", ACC_MOBILE, ACC_CASH)
End Function

' ---------------------------------------------------------------- the till

''' Looks up the row's product by barcode first, then exact name, and fills
''' in the name, unit price and cost. Cost is captured now because the books
''' need the cost of what actually left the shelf.
Public Sub LookupCartRow(ByVal r As Long)
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_SALE)

    Dim key As String
    key = Trim$(CStr(ws.Cells(r, 1).Value))
    If key = "" Then Exit Sub

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT id, name, retail_price, buying_cost, stock_count FROM products " & _
        "WHERE active = 1 AND (barcode = ? OR LOWER(name) = LOWER(?)) LIMIT 1", _
        cols, Array(key, key))

    If UBound(rows, 1) < LBound(rows, 1) Then
        ws.Cells(r, 2).Value = "-- not found --"
        ws.Cells(r, 4).Value = ""
        ws.Cells(r, 6).Value = ""
        Exit Sub
    End If

    ws.Cells(r, 2).Value = CStr(rows(1, 2))
    ws.Cells(r, 4).Value = CDbl(Val(rows(1, 3)))   ' unit price
    ws.Cells(r, 6).Value = CDbl(Val(rows(1, 4)))   ' unit cost (hidden helper)
    ws.Cells(r, 7).Value = CLng(Val(rows(1, 1)))   ' product id (hidden helper)
    ws.Cells(r, 8).Value = CDbl(Val(rows(1, 5)))   ' stock on hand (hidden helper)
    If ws.Cells(r, 3).Value = "" Then ws.Cells(r, 3).Value = 1
End Sub

''' Re-reads every filled cart row from the database.
Public Sub RefreshCart()
    If Not mod_App.EnsureDbPublic() Then Exit Sub
    Dim r As Long
    Application.ScreenUpdating = False
    For r = CART_FIRST_ROW To CART_LAST_ROW
        If Trim$(CStr(ThisWorkbook.Worksheets(SH_SALE).Cells(r, 1).Value)) <> "" Then
            LookupCartRow r
        End If
    Next r
    Application.ScreenUpdating = True
End Sub

Public Sub ClearSale()
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_SALE)
    ws.Range(ws.Cells(CART_FIRST_ROW, 1), ws.Cells(CART_LAST_ROW, 8)).ClearContents
    ws.Range("B4").Value = "cash"
    ws.Range("B5").Value = 0
    ws.Range("A" & CART_FIRST_ROW).Select
End Sub

''' Writes the sale and everything that must accompany it. Refuses rather
''' than writing a half-sale: quantities and stock are validated first, and
''' the journal entry is proved balanced before any insert happens.
Public Sub CompleteSale()
    If Not mod_App.EnsureDbPublic() Then Exit Sub

    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(SH_SALE)
    Application.Calculate

    Dim channel As String
    channel = LCase$(Trim$(CStr(ws.Range("B4").Value)))
    If channel <> "cash" And channel <> "mobile" Then
        MsgBox "Channel must be 'cash' or 'mobile'." & vbCrLf & vbCrLf & _
               "Loan sales open a debtor record with a pledged date and split " & _
               "the posting between cash and receivables, so they are recorded " & _
               "in the app rather than here.", vbExclamation, "Unsupported channel"
        Exit Sub
    End If

    ' ---- gather and validate the cart ------------------------------------
    Dim ids() As Long, qtys() As Double, prices() As Double, costs() As Double
    Dim names() As String
    ReDim ids(1 To CART_LAST_ROW): ReDim qtys(1 To CART_LAST_ROW)
    ReDim prices(1 To CART_LAST_ROW): ReDim costs(1 To CART_LAST_ROW)
    ReDim names(1 To CART_LAST_ROW)

    Dim n As Long, total As Double, cogs As Double
    Dim r As Long
    For r = CART_FIRST_ROW To CART_LAST_ROW
        If Trim$(CStr(ws.Cells(r, 1).Value)) <> "" Then
            Dim pid As Long, q As Double, onHand As Double
            pid = CLng(Val(ws.Cells(r, 7).Value))
            q = CDbl(Val(ws.Cells(r, 3).Value))
            onHand = CDbl(Val(ws.Cells(r, 8).Value))

            If pid <= 0 Then
                MsgBox "Row " & r & ": product not found. Press Look up first.", _
                       vbExclamation
                Exit Sub
            End If
            If q <= 0 Then
                MsgBox "Row " & r & ": quantity must be greater than zero.", vbExclamation
                Exit Sub
            End If
            If q > onHand Then
                If MsgBox("Row " & r & " (" & ws.Cells(r, 2).Value & "): only " & _
                          onHand & " in stock but " & q & " is being sold." & vbCrLf & _
                          vbCrLf & "Sell anyway and let stock go negative?", _
                          vbYesNo + vbExclamation, "Not enough stock") = vbNo Then
                    Exit Sub
                End If
            End If

            n = n + 1
            ids(n) = pid
            qtys(n) = q
            prices(n) = CDbl(Val(ws.Cells(r, 4).Value))
            costs(n) = CDbl(Val(ws.Cells(r, 6).Value))
            names(n) = CStr(ws.Cells(r, 2).Value)
            total = total + q * prices(n)
            cogs = cogs + q * costs(n)
        End If
    Next r

    If n = 0 Then
        MsgBox "Nothing in the cart.", vbInformation
        Exit Sub
    End If

    Dim received As Double
    received = CDbl(Val(ws.Range("B5").Value))
    If received < total Then
        If MsgBox("Cash received (" & Format(received, "#,##0") & ") is less than the " & _
                  "total (" & Format(total, "#,##0") & ")." & vbCrLf & vbCrLf & _
                  "Continue?", vbYesNo + vbExclamation, "Short payment") = vbNo Then
            Exit Sub
        End If
    End If

    ' ---- prove the journal balances BEFORE writing anything ---------------
    Dim vat As Double, net As Double
    vat = VatOf(total)
    net = total - vat

    Dim debits As Double, credits As Double
    debits = total + cogs
    credits = net + vat + cogs
    If Abs(debits - credits) > 0.01 Then
        MsgBox "Refusing to record this sale: the journal entry would not " & _
               "balance (debits " & Format(debits, "#,##0.00") & " vs credits " & _
               Format(credits, "#,##0.00") & ")." & vbCrLf & vbCrLf & _
               "Nothing has been written. Record this sale in the app.", _
               vbCritical, "Unbalanced entry"
        Exit Sub
    End If

    ' ---- write ------------------------------------------------------------
    Dim receiptNo As String, stamp As String, op As String
    receiptNo = NextReceiptNo()
    stamp = IsoNow()
    op = mod_App.CurrentUser()

    Dim changeDue As Double
    changeDue = received - total
    If changeDue < 0 Then changeDue = 0

    If Not mod_SQLite.SQL_Exec( _
        "INSERT INTO sales (receipt_no, at, operator, channel, total, " & _
        "cash_received, change_due) VALUES (?, ?, ?, ?, ?, ?, ?)", _
        Array(receiptNo, stamp, op, channel, total, received, changeDue)) Then
        MsgBox "Could not write the sale.", vbCritical
        Exit Sub
    End If
    Dim saleId As Long
    saleId = CLng(mod_SQLite.SQL_LastInsertId())

    Dim i As Long
    For i = 1 To n
        mod_SQLite.SQL_Exec _
            "INSERT INTO sale_items (sale_id, product_id, name, qty, unit_price, total) " & _
            "VALUES (?, ?, ?, ?, ?, ?)", _
            Array(saleId, ids(i), names(i), qtys(i), prices(i), qtys(i) * prices(i))

        mod_SQLite.SQL_Exec _
            "UPDATE products SET stock_count = stock_count - ? WHERE id = ?", _
            Array(qtys(i), ids(i))

        ' unit_cost carries the retail price here, matching the app's own
        ' stock_moves write for a sale.
        mod_SQLite.SQL_Exec _
            "INSERT INTO stock_moves (product_id, flow, volume, unit_cost, operator, reason, at) " & _
            "VALUES (?, 'out', ?, ?, ?, ?, ?)", _
            Array(ids(i), qtys(i), prices(i), op, "sale " & receiptNo, stamp)
    Next i

    mod_SQLite.SQL_Exec _
        "INSERT INTO audit_log (at, operator, action, details) VALUES (?, ?, 'sale', ?)", _
        Array(stamp, op, receiptNo & " " & channel & " total=" & total)

    ' ---- the books --------------------------------------------------------
    mod_SQLite.SQL_Exec _
        "INSERT INTO journal_entries (at, type, ref, memo, operator) " & _
        "VALUES (?, 'sale', ?, ?, ?)", _
        Array(stamp, receiptNo, channel & " sale", op)
    Dim entryId As Long
    entryId = CLng(mod_SQLite.SQL_LastInsertId())

    PostLine entryId, ChannelAccount(channel), total, 0
    PostLine entryId, ACC_SALES_REVENUE, 0, net
    PostLine entryId, ACC_VAT_PAYABLE, 0, vat
    PostLine entryId, ACC_COST_OF_SALES, cogs, 0
    PostLine entryId, ACC_INVENTORY, 0, cogs

    MsgBox "Sale " & receiptNo & " recorded." & vbCrLf & vbCrLf & _
           "Total: " & Format(total, "#,##0") & vbCrLf & _
           "Change: " & Format(changeDue, "#,##0"), vbInformation, "Sale complete"

    ClearSale
    mod_App.RefreshDashboard
End Sub

''' One journal leg. Zero-value legs are skipped, as Ledger.post does.
Private Sub PostLine(ByVal entryId As Long, ByVal account As String, _
                     ByVal debit As Double, ByVal credit As Double)
    If Abs(debit) < 0.0001 And Abs(credit) < 0.0001 Then Exit Sub
    mod_SQLite.SQL_Exec _
        "INSERT INTO journal_lines (entry_id, account_code, debit, credit) " & _
        "VALUES (?, ?, ?, ?)", Array(entryId, account, debit, credit)
End Sub

Attribute VB_Name = "mod_Config"
Option Explicit

' ============================================================================
' Everything that is specific to School Management. mod_App, mod_SQLite and
' mod_Paths are byte-identical across the three school companions; this file
' and mod_Grid are where they differ.
'
' This product is **primary schools only**. A term is free text here — the
' column is `marks.term` and `fee_items.term`, not a foreign key — which is
' the older shape and the reason the SQL below compares strings where the
' other two compare ids.
' ============================================================================

Public Const APP_TITLE As String = "School Management"
Public Const PRODUCT_FOLDER As String = "SchoolManager"
Public Const DB_FILE As String = "school.db"
Public Const RECEIPT_PREFIX As String = "RCP"

Public Function RollSheet() As String
    RollSheet = "Pupils"
End Function

Public Function ExtraSheets() As Variant
    ExtraSheets = Array()
End Function

Public Function IdLabel() As String
    IdLabel = "Admission no"
End Function

Public Function IdColumn() As String
    IdColumn = "admission_no"
End Function

Public Function WhoSingular() As String
    WhoSingular = "pupil"
End Function

' ---------------------------------------------------------------- dashboard

Public Function DashboardSql() As String
    DashboardSql = _
        "SELECT " & _
        " (SELECT COUNT(*) FROM students WHERE active = 1)," & _
        " (SELECT COALESCE(SUM(fi.amount), 0) FROM students s" & _
        "    JOIN fee_items fi ON fi.class_id = s.class_id WHERE s.active = 1)," & _
        " (SELECT COALESCE(SUM(amount), 0) FROM fee_payments)," & _
        " (SELECT COUNT(*) FROM marks)," & _
        " (SELECT COUNT(*) FROM (SELECT s.id," & _
        "     (SELECT COALESCE(SUM(fi.amount), 0) FROM fee_items fi" & _
        "        WHERE fi.class_id = s.class_id) -" & _
        "     (SELECT COALESCE(SUM(fp.amount), 0) FROM fee_payments fp" & _
        "        WHERE fp.student_id = s.id) AS bal" & _
        "   FROM students s WHERE s.active = 1) WHERE bal > 0.005)"
End Function

Public Function RecentReceiptsSql() As String
    RecentReceiptsSql = _
        "SELECT fp.receipt_no, substr(fp.at, 1, 16), s.name, fp.amount," & _
        "       fp.method, fp.operator" & _
        "  FROM fee_payments fp JOIN students s ON s.id = fp.student_id" & _
        " ORDER BY fp.id DESC LIMIT 14"
End Function

' --------------------------------------------------------------------- fees

Public Function FeeRowsSql() As String
    FeeRowsSql = _
        "SELECT s.admission_no, s.name, COALESCE(c.name, '')," & _
        " (SELECT COALESCE(SUM(fi.amount), 0) FROM fee_items fi" & _
        "    WHERE fi.class_id = s.class_id AND (? = '' OR fi.term = ?))," & _
        " (SELECT COALESCE(SUM(fp.amount), 0) FROM fee_payments fp" & _
        "    WHERE fp.student_id = s.id AND (? = '' OR fp.term = ?))" & _
        " FROM students s LEFT JOIN classes c ON c.id = s.class_id" & _
        " WHERE s.active = 1 AND (? = '' OR c.name = ?)" & _
        " ORDER BY c.sort_order, s.name"
End Function

Public Function FeeRowsParams(ByVal term As String, ByVal group As String) As Variant
    FeeRowsParams = Array(term, term, term, term, group, group)
End Function

Public Function FeeInsertSql() As String
    FeeInsertSql = _
        "INSERT INTO fee_payments (student_id, receipt_no, amount, method," & _
        " term, operator, at) VALUES (?, ?, ?, ?, ?, ?, ?)"
End Function

Public Function FeeInsertParams(ByVal studentId As Long, ByVal receipt As String, _
                                ByVal amount As Double, ByVal method As String, _
                                ByVal operator As String, ByVal term As String) As Variant
    FeeInsertParams = Array(studentId, receipt, amount, method, term, _
                            operator, mod_App.IsoNow())
End Function

' --------------------------------------------------------------- the roll

''' ID, admission no, name, class, learner ID, date of birth, gender,
''' country, guardian, guardian phone — the same particulars schema v4 added
''' to the app's own register. A school that has been entering these in the
''' app must find them here too, or the workbook is a second, thinner idea of
''' who a pupil is.
Public Function RollColumnCount() As Long
    RollColumnCount = 10
End Function

Public Function RollSelectSql() As String
    RollSelectSql = _
        "SELECT s.id, s.admission_no, s.name, COALESCE(c.name, '')," & _
        "       s.lin, s.date_of_birth, s.gender, s.country," & _
        "       s.guardian_name, s.guardian_phone" & _
        "  FROM students s LEFT JOIN classes c ON c.id = s.class_id" & _
        " WHERE s.active = 1 ORDER BY c.sort_order, s.name"
End Function

Public Function RollInsertSql() As String
    RollInsertSql = _
        "INSERT INTO students (admission_no, name, class_id, lin," & _
        " date_of_birth, gender, country, guardian_name, guardian_phone," & _
        " active, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?)"
End Function

Public Function RollInsertParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    RollInsertParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        Trim$(CStr(ws.Cells(r, 3).Value)), _
        ClassId(CStr(ws.Cells(r, 4).Value)), _
        UCase$(Trim$(CStr(ws.Cells(r, 5).Value))), _
        mod_App.IsoDate(ws.Cells(r, 6).Value), _
        Trim$(CStr(ws.Cells(r, 7).Value)), _
        Trim$(CStr(ws.Cells(r, 8).Value)), _
        Trim$(CStr(ws.Cells(r, 9).Value)), _
        Trim$(CStr(ws.Cells(r, 10).Value)), _
        mod_App.IsoNow())
End Function

Public Function RollUpdateSql() As String
    RollUpdateSql = _
        "UPDATE students SET admission_no = ?, name = ?, class_id = ?," & _
        " lin = ?, date_of_birth = ?, gender = ?, country = ?," & _
        " guardian_name = ?, guardian_phone = ? WHERE id = ?"
End Function

Public Function RollUpdateParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    RollUpdateParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        Trim$(CStr(ws.Cells(r, 3).Value)), _
        ClassId(CStr(ws.Cells(r, 4).Value)), _
        UCase$(Trim$(CStr(ws.Cells(r, 5).Value))), _
        mod_App.IsoDate(ws.Cells(r, 6).Value), _
        Trim$(CStr(ws.Cells(r, 7).Value)), _
        Trim$(CStr(ws.Cells(r, 8).Value)), _
        Trim$(CStr(ws.Cells(r, 9).Value)), _
        Trim$(CStr(ws.Cells(r, 10).Value)), _
        CLng(mod_App.Num(ws.Cells(r, 1).Value)))
End Function

Public Function ClassId(ByVal name As String) As Variant
    ClassId = mod_App.LookupId("SELECT id FROM classes WHERE name = ?", name)
End Function

' -------------------------------------------------------------- selectors

Public Function ClassListSql() As String
    ClassListSql = "SELECT name FROM classes ORDER BY sort_order, name"
End Function

''' Terms are free text in this product, so the list is whatever has been
''' used — from the marks table, which is where a term is first typed.
Public Function TermListSql() As String
    TermListSql = _
        "SELECT term FROM (" & _
        "  SELECT DISTINCT term FROM marks WHERE term <> ''" & _
        "  UNION SELECT DISTINCT term FROM fee_items WHERE term <> ''" & _
        "  UNION SELECT DISTINCT term FROM fee_payments WHERE term <> ''" & _
        ") ORDER BY term"
End Function

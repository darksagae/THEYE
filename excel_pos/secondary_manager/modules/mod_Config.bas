Attribute VB_Name = "mod_Config"
Option Explicit

' ============================================================================
' Everything specific to Secondary Management.
'
' Two things make this product's SQL different from the primary one:
'
'   * A **term is a row**, not free text, so everything joins on `term_id`.
'   * A **class carries a level** — 'o' or 'a' — and the level decides which
'     assessment components apply. One school runs S1 to S6 at once, so the
'     level cannot be a property of the install.
' ============================================================================

Public Const APP_TITLE As String = "Secondary Management"
Public Const PRODUCT_FOLDER As String = "SecondaryManager"
Public Const DB_FILE As String = "secondary.db"
Public Const RECEIPT_PREFIX As String = "RCP"

Public Function RollSheet() As String
    RollSheet = "Students"
End Function

Public Function ExtraSheets() As Variant
    ExtraSheets = Array("Results")
End Function

Public Function IdLabel() As String
    IdLabel = "Admission no"
End Function

Public Function IdColumn() As String
    IdColumn = "admission_no"
End Function

Public Function WhoSingular() As String
    WhoSingular = "student"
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
        "    WHERE fi.class_id = s.class_id" & _
        "      AND (? = '' OR fi.term_id = (SELECT id FROM terms WHERE name = ?)))," & _
        " (SELECT COALESCE(SUM(fp.amount), 0) FROM fee_payments fp" & _
        "    WHERE fp.student_id = s.id" & _
        "      AND (? = '' OR fp.term_id = (SELECT id FROM terms WHERE name = ?)))" & _
        " FROM students s LEFT JOIN classes c ON c.id = s.class_id" & _
        " WHERE s.active = 1 AND (? = '' OR c.name = ?)" & _
        " ORDER BY c.sort_order, s.name"
End Function

Public Function FeeRowsParams(ByVal term As String, ByVal group As String) As Variant
    FeeRowsParams = Array(term, term, term, term, group, group)
End Function

Public Function FeeInsertSql() As String
    FeeInsertSql = _
        "INSERT INTO fee_payments (student_id, term_id, receipt_no, amount," & _
        " method, operator, at) VALUES (?, ?, ?, ?, ?, ?, ?)"
End Function

Public Function FeeInsertParams(ByVal studentId As Long, ByVal receipt As String, _
                                ByVal amount As Double, ByVal method As String, _
                                ByVal operator As String, ByVal term As String) As Variant
    FeeInsertParams = Array(studentId, TermId(term), receipt, amount, method, _
                            operator, mod_App.IsoNow())
End Function

' --------------------------------------------------------------- the roll

''' ID, admission no, name, class, learner ID, date of birth, gender,
''' country, guardian, guardian phone — the same particulars the app's own
''' register carries. A school that has been entering these in the app must
''' find them here too, or the workbook is a second, thinner idea of who a
''' student is.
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

' ---------------------------------------------------------------- lookups

Public Function ClassId(ByVal name As String) As Variant
    ClassId = mod_App.LookupId("SELECT id FROM classes WHERE name = ?", name)
End Function

Public Function TermId(ByVal name As String) As Variant
    TermId = mod_App.LookupId("SELECT id FROM terms WHERE name = ?", name)
End Function

Public Function ClassLevel(ByVal name As String) As String
    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query("SELECT level FROM classes WHERE name = ?", _
                                cols, Array(name))
    If UBound(rows, 1) >= LBound(rows, 1) Then ClassLevel = CStr(rows(1, 1))
End Function

' -------------------------------------------------------------- selectors

Public Function ClassListSql() As String
    ClassListSql = "SELECT name FROM classes ORDER BY sort_order, name"
End Function

Public Function TermListSql() As String
    TermListSql = "SELECT name FROM terms ORDER BY sort_key"
End Function

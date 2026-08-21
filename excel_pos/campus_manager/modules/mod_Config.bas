Attribute VB_Name = "mod_Config"
Option Explicit

' ============================================================================
' Everything specific to Campus Management.
'
' A university student does not sit in a class, so almost every query here
' goes through `enrolments` instead. Fees are billed per semester off the
' programme, and the roll carries an intake and a study mode because one
' programme runs day, evening and weekend at once.
' ============================================================================

Public Const APP_TITLE As String = "Campus Management"
Public Const PRODUCT_FOLDER As String = "CampusManager"
Public Const DB_FILE As String = "campus.db"
Public Const RECEIPT_PREFIX As String = "FEE"

Public Function RollSheet() As String
    RollSheet = "Students"
End Function

Public Function ExtraSheets() As Variant
    ExtraSheets = Array("Progression")
End Function

Public Function IdLabel() As String
    IdLabel = "Registration no"
End Function

Public Function IdColumn() As String
    IdColumn = "registration_no"
End Function

Public Function WhoSingular() As String
    WhoSingular = "student"
End Function

' ---------------------------------------------------------------- dashboard

Public Function DashboardSql() As String
    DashboardSql = _
        "SELECT " & _
        " (SELECT COUNT(*) FROM students WHERE active = 1)," & _
        " (SELECT COALESCE(SUM(p.fee_per_semester), 0) FROM students s" & _
        "    JOIN programmes p ON p.id = s.programme_id WHERE s.active = 1)," & _
        " (SELECT COALESCE(SUM(amount), 0) FROM fee_payments)," & _
        " (SELECT COUNT(*) FROM enrolments WHERE score IS NOT NULL)," & _
        " (SELECT COUNT(*) FROM (SELECT s.id," & _
        "     COALESCE((SELECT p.fee_per_semester FROM programmes p" & _
        "                WHERE p.id = s.programme_id), 0) -" & _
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

''' Charged is the programme's fee for the semester, which is how the app
''' bills: one figure per semester rather than a list of items.
Public Function FeeRowsSql() As String
    FeeRowsSql = _
        "SELECT s.registration_no, s.name, COALESCE(p.code, '')," & _
        "       COALESCE(p.fee_per_semester, 0)," & _
        " (SELECT COALESCE(SUM(fp.amount), 0) FROM fee_payments fp" & _
        "    WHERE fp.student_id = s.id" & _
        "      AND (? = '' OR fp.semester_id =" & _
        "           (SELECT id FROM semesters WHERE name = ?)))" & _
        " FROM students s LEFT JOIN programmes p ON p.id = s.programme_id" & _
        " WHERE s.active = 1 AND (? = '' OR p.code = ?)" & _
        " ORDER BY s.name"
End Function

Public Function FeeRowsParams(ByVal term As String, ByVal group As String) As Variant
    FeeRowsParams = Array(term, term, group, group)
End Function

Public Function FeeInsertSql() As String
    FeeInsertSql = _
        "INSERT INTO fee_payments (student_id, semester_id, receipt_no," & _
        " amount, method, operator, at) VALUES (?, ?, ?, ?, ?, ?, ?)"
End Function

Public Function FeeInsertParams(ByVal studentId As Long, ByVal receipt As String, _
                                ByVal amount As Double, ByVal method As String, _
                                ByVal operator As String, ByVal term As String) As Variant
    FeeInsertParams = Array(studentId, SemesterId(term), receipt, amount, _
                            method, operator, mod_App.IsoNow())
End Function

' --------------------------------------------------------------- the roll

Public Function RollColumnCount() As Long
    RollColumnCount = 8
End Function

Public Function RollSelectSql() As String
    RollSelectSql = _
        "SELECT s.id, s.registration_no, s.name, COALESCE(p.code, '')," & _
        "       s.year_of_study, COALESCE(i.name, ''), s.study_mode, s.phone" & _
        "  FROM students s" & _
        "  LEFT JOIN programmes p ON p.id = s.programme_id" & _
        "  LEFT JOIN intakes i ON i.id = s.intake_id" & _
        " WHERE s.active = 1 ORDER BY s.name"
End Function

Public Function RollInsertSql() As String
    RollInsertSql = _
        "INSERT INTO students (registration_no, name, programme_id," & _
        " year_of_study, intake_id, study_mode, phone, active, created_at)" & _
        " VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?)"
End Function

Public Function RollInsertParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    RollInsertParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        Trim$(CStr(ws.Cells(r, 3).Value)), _
        ProgrammeId(CStr(ws.Cells(r, 4).Value)), _
        YearOf(ws.Cells(r, 5).Value), _
        IntakeId(CStr(ws.Cells(r, 6).Value)), _
        ModeOf(CStr(ws.Cells(r, 7).Value)), _
        Trim$(CStr(ws.Cells(r, 8).Value)), _
        mod_App.IsoNow())
End Function

Public Function RollUpdateSql() As String
    RollUpdateSql = _
        "UPDATE students SET registration_no = ?, name = ?, programme_id = ?," & _
        " year_of_study = ?, intake_id = ?, study_mode = ?, phone = ?" & _
        " WHERE id = ?"
End Function

Public Function RollUpdateParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    RollUpdateParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        Trim$(CStr(ws.Cells(r, 3).Value)), _
        ProgrammeId(CStr(ws.Cells(r, 4).Value)), _
        YearOf(ws.Cells(r, 5).Value), _
        IntakeId(CStr(ws.Cells(r, 6).Value)), _
        ModeOf(CStr(ws.Cells(r, 7).Value)), _
        Trim$(CStr(ws.Cells(r, 8).Value)), _
        CLng(mod_App.Num(ws.Cells(r, 1).Value)))
End Function

Private Function YearOf(ByVal v As Variant) As Long
    Dim y As Long
    y = CLng(mod_App.Num(v))
    If y < 1 Then y = 1
    YearOf = y
End Function

''' The column has a CHECK constraint, so an unknown mode would be rejected
''' by SQLite with an error nobody can read. Falling back to 'day' keeps the
''' bulk paste working when somebody types "Day " or leaves it blank.
Private Function ModeOf(ByVal v As String) As String
    Dim m As String
    m = LCase$(Trim$(v))
    Select Case m
        Case "day", "evening", "weekend", "distance": ModeOf = m
        Case Else: ModeOf = "day"
    End Select
End Function

' ---------------------------------------------------------------- lookups

Public Function ProgrammeId(ByVal code As String) As Variant
    ProgrammeId = mod_App.LookupId( _
        "SELECT id FROM programmes WHERE code = ?", UCase$(Trim$(code)))
End Function

Public Function IntakeId(ByVal name As String) As Variant
    IntakeId = mod_App.LookupId("SELECT id FROM intakes WHERE name = ?", name)
End Function

Public Function SemesterId(ByVal name As String) As Variant
    SemesterId = mod_App.LookupId("SELECT id FROM semesters WHERE name = ?", name)
End Function

' -------------------------------------------------------------- selectors

Public Function ClassListSql() As String
    ClassListSql = "SELECT code FROM programmes ORDER BY code"
End Function

Public Function TermListSql() As String
    TermListSql = "SELECT name FROM semesters ORDER BY sort_key"
End Function

Public Function CourseListSql() As String
    CourseListSql = "SELECT code FROM courses ORDER BY code"
End Function

Attribute VB_Name = "mod_Grid"
Option Explicit

' ============================================================================
' The mark grid, and the class results sheet.
'
' A secondary mark is not one number. It is a number **per paper per
' assessment component**, and both counts come from the database rather than
' from anything this file assumes:
'
'   * The component list depends on the **class's level**. O-level is
'     Continuous Assessment 20% plus End of Cycle Examination 80%; A-level is
'     a single Examination at 100%, until the 2028 reform adds coursework.
'     Pick the component on the selector row and the grid is that component.
'   * The paper count is **per subject**. The abridged A-level curriculum cut
'     every subject to two papers for the 2026 UACE — Biology went from three
'     — so a subject with more than one paper gets a column per paper, headed
'     "Biology P1", "Biology P2".
'
' A blank cell is not marked, and clearing one deletes the mark rather than
' storing zero. The weighted total re-normalises over whatever is present, so
' a zero and a blank produce very different report cards.
' ============================================================================

Private Const FIRST_MARK_COL As Long = 4   ' 1 = id, 2 = name, 3 = admission

' Column i of the grid is subject mColSubject(i), paper mColPaper(i).
Private mColSubject() As Long
Private mColPaper() As Long
Private mColCount As Long

Private mStudentIds() As Long
Private mStudentCount As Long
Private mComponentId As Long
Private mTermId As Long

Public Sub GoMarks()
    mod_App.ShowOnly mod_App.SH_MARKS
    PrepareSelectors
End Sub

Private Sub PrepareSelectors()
    If Not mod_App.RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_App.SH_MARKS)
    mod_App.FillSelector ws, "B" & mod_App.SEL_ROW, mod_Config.ClassListSql()
    mod_App.FillSelector ws, "D" & mod_App.SEL_ROW, mod_Config.TermListSql()
    RefreshComponents
End Sub

''' The component list follows the class, because the two levels are assessed
''' differently and offering an O-level component on an S6 class would be
''' offering a mark that cannot exist.
Public Sub RefreshComponents()
    If Not mod_App.RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_App.SH_MARKS)
    Dim level As String
    level = mod_Config.ClassLevel(Trim$(CStr(ws.Range("B" & mod_App.SEL_ROW).Value)))
    If level = "" Then Exit Sub

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT name FROM assessment_components WHERE level = ? ORDER BY sort_order", _
        cols, Array(level))
    If UBound(rows, 1) < LBound(rows, 1) Then Exit Sub

    Dim list As String, r As Long
    For r = 1 To UBound(rows, 1)
        If list <> "" Then list = list & ","
        list = list & CStr(rows(r, 1))
    Next r
    With ws.Range("F" & mod_App.SEL_ROW).Validation
        .Delete
        On Error Resume Next
        .Add Type:=xlValidateList, AlertStyle:=xlValidAlertStop, _
             Operator:=xlBetween, Formula1:=list
        On Error GoTo 0
    End With
    ' Reset rather than keep: last class's component may not exist here.
    ws.Range("F" & mod_App.SEL_ROW).Value = CStr(rows(1, 1))
End Sub

' ------------------------------------------------------------------- load

Public Sub LoadMarks()
    If Not mod_App.RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_App.SH_MARKS)

    Dim className As String, term As String, component As String
    className = Trim$(CStr(ws.Range("B" & mod_App.SEL_ROW).Value))
    term = Trim$(CStr(ws.Range("D" & mod_App.SEL_ROW).Value))
    component = Trim$(CStr(ws.Range("F" & mod_App.SEL_ROW).Value))
    If className = "" Or term = "" Or component = "" Then
        MsgBox "Pick a class, a term and a component first.", vbExclamation, _
               mod_Config.APP_TITLE
        Exit Sub
    End If

    Dim level As String
    level = mod_Config.ClassLevel(className)

    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT id FROM assessment_components WHERE level = ? AND name = ?", _
        cols, Array(level, component))
    If UBound(rows, 1) < LBound(rows, 1) Then
        MsgBox "No component called """ & component & """ at this level.", _
               vbExclamation, mod_Config.APP_TITLE
        Exit Sub
    End If
    mComponentId = CLng(mod_App.Num(rows(1, 1)))
    mTermId = CLng(mod_App.Num(mod_Config.TermId(term)))

    ws.Range(ws.Cells(mod_App.HEAD_ROW, 1), _
             ws.Cells(mod_App.HEAD_ROW + mod_App.BODY_ROWS, 30)).ClearContents

    ' Subjects this class is actually taking, with their paper counts. Taken
    ' from student_subjects rather than the whole catalogue: an S6 science
    ' class does not sit History, and offering the column invites a mark
    ' nobody can explain later.
    Dim subjects As Variant
    subjects = mod_SQLite.SQL_Query( _
        "SELECT DISTINCT sub.id, sub.name, sub.papers" & _
        "  FROM student_subjects ss" & _
        "  JOIN subjects sub ON sub.id = ss.subject_id" & _
        "  JOIN students st ON st.id = ss.student_id" & _
        "  JOIN classes c ON c.id = st.class_id" & _
        " WHERE c.name = ? ORDER BY sub.name", cols, Array(className))
    If UBound(subjects, 1) < LBound(subjects, 1) Then
        MsgBox "Nobody in " & className & " has any subjects yet. Assign them " & _
               "in the app first.", vbExclamation, mod_Config.APP_TITLE
        Exit Sub
    End If

    ws.Cells(mod_App.HEAD_ROW, 1).Value = "ID"
    ws.Cells(mod_App.HEAD_ROW, 2).Value = "Student"
    ws.Cells(mod_App.HEAD_ROW, 3).Value = mod_Config.IdLabel()

    ReDim mColSubject(1 To 27)
    ReDim mColPaper(1 To 27)
    mColCount = 0
    Dim i As Long, p As Long
    For i = 1 To UBound(subjects, 1)
        Dim papers As Long
        papers = CLng(mod_App.Num(subjects(i, 3)))
        If papers < 1 Then papers = 1
        For p = 1 To papers
            If mColCount >= 27 Then Exit For
            mColCount = mColCount + 1
            mColSubject(mColCount) = CLng(mod_App.Num(subjects(i, 1)))
            mColPaper(mColCount) = p
            ws.Cells(mod_App.HEAD_ROW, FIRST_MARK_COL - 1 + mColCount).Value = _
                IIf(papers = 1, CStr(subjects(i, 2)), CStr(subjects(i, 2)) & " P" & p)
        Next p
    Next i

    Dim students As Variant
    students = mod_SQLite.SQL_Query( _
        "SELECT s.id, s.name, s.admission_no FROM students s" & _
        "  JOIN classes c ON c.id = s.class_id" & _
        " WHERE s.active = 1 AND c.name = ? ORDER BY s.name", cols, Array(className))
    If UBound(students, 1) < LBound(students, 1) Then
        MsgBox "Nobody is in " & className & ".", vbExclamation, mod_Config.APP_TITLE
        mStudentCount = 0
        Exit Sub
    End If

    mStudentCount = UBound(students, 1)
    ReDim mStudentIds(1 To mStudentCount)
    Dim r As Long
    For r = 1 To mStudentCount
        mStudentIds(r) = CLng(mod_App.Num(students(r, 1)))
        ws.Cells(mod_App.BODY_ROW - 1 + r, 1).Value = mStudentIds(r)
        ws.Cells(mod_App.BODY_ROW - 1 + r, 2).Value = students(r, 2)
        ws.Cells(mod_App.BODY_ROW - 1 + r, 3).Value = students(r, 3)
    Next r

    Dim marks As Variant
    marks = mod_SQLite.SQL_Query( _
        "SELECT m.student_id, m.subject_id, m.paper, m.score FROM marks m" & _
        "  JOIN students s ON s.id = m.student_id" & _
        "  JOIN classes c ON c.id = s.class_id" & _
        " WHERE c.name = ? AND m.term_id = ? AND m.component_id = ?", _
        cols, Array(className, mTermId, mComponentId))
    If UBound(marks, 1) >= LBound(marks, 1) Then
        For i = 1 To UBound(marks, 1)
            Dim rr As Long, cc As Long
            rr = RowOfStudent(CLng(mod_App.Num(marks(i, 1))))
            cc = ColOf(CLng(mod_App.Num(marks(i, 2))), CLng(mod_App.Num(marks(i, 3))))
            If rr > 0 And cc > 0 Then ws.Cells(rr, cc).Value = mod_App.Num(marks(i, 4))
        Next i
    End If

    ws.Range("H3").Value = mStudentCount & " students, " & mColCount & _
        " mark columns, " & component & ". Blank means not marked."
End Sub

Private Function RowOfStudent(ByVal id As Long) As Long
    Dim r As Long
    For r = 1 To mStudentCount
        If mStudentIds(r) = id Then RowOfStudent = mod_App.BODY_ROW - 1 + r: Exit Function
    Next r
End Function

Private Function ColOf(ByVal subjectId As Long, ByVal paper As Long) As Long
    Dim i As Long
    For i = 1 To mColCount
        If mColSubject(i) = subjectId And mColPaper(i) = paper Then
            ColOf = FIRST_MARK_COL - 1 + i
            Exit Function
        End If
    Next i
End Function

' ------------------------------------------------------------------- save

Public Sub SaveMarks()
    If Not mod_App.RequireSignedIn() Then Exit Sub
    If mStudentCount = 0 Or mColCount = 0 Then
        MsgBox "Load a class first.", vbExclamation, mod_Config.APP_TITLE
        Exit Sub
    End If

    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_App.SH_MARKS)

    Dim saved As Long, cleared As Long, bad As Long, rejected As String
    Dim r As Long, i As Long
    For r = 1 To mStudentCount
        For i = 1 To mColCount
            Dim cell As Range
            Set cell = ws.Cells(mod_App.BODY_ROW - 1 + r, FIRST_MARK_COL - 1 + i)

            If mod_App.IsBlank(cell.Value) Then
                If mod_SQLite.SQL_Exec( _
                    "DELETE FROM marks WHERE student_id = ? AND subject_id = ?" & _
                    " AND term_id = ? AND component_id = ? AND paper = ?", _
                    Array(mStudentIds(r), mColSubject(i), mTermId, _
                          mComponentId, mColPaper(i))) Then
                    cleared = cleared + 1
                End If
            Else
                Dim v As Double
                v = mod_App.Num(cell.Value)
                If v < 0 Or v > 100 Then
                    bad = bad + 1
                    If bad <= 6 Then
                        rejected = rejected & vbCrLf & "  " & _
                            cell.Address(False, False) & "  " & _
                            ws.Cells(mod_App.BODY_ROW - 1 + r, 2).Value & _
                            " — " & cell.Value
                    End If
                Else
                    If mod_SQLite.SQL_Exec( _
                        "INSERT INTO marks (student_id, subject_id, term_id," & _
                        " component_id, paper, score) VALUES (?, ?, ?, ?, ?, ?)" & _
                        " ON CONFLICT(student_id, subject_id, term_id," & _
                        " component_id, paper) DO UPDATE SET score = excluded.score", _
                        Array(mStudentIds(r), mColSubject(i), mTermId, _
                              mComponentId, mColPaper(i), v)) Then
                        saved = saved + 1
                    End If
                End If
            End If
        Next i
    Next r

    mod_App.Audit "marks-saved", saved & " saved, " & cleared & " cleared"

    Dim msg As String
    msg = saved & " marks saved, " & cleared & " cleared."
    If bad > 0 Then
        msg = msg & vbCrLf & vbCrLf & bad & " refused — a mark must be " & _
              "between 0 and 100:" & rejected
        If bad > 6 Then msg = msg & vbCrLf & "  ... and " & (bad - 6) & " more."
        MsgBox msg, vbExclamation, mod_Config.APP_TITLE
    Else
        MsgBox msg, vbInformation, mod_Config.APP_TITLE
    End If
End Sub

' ---------------------------------------------------------------- results

Public Sub GoResults()
    mod_App.ShowOnly "Results"
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets("Results")
    mod_App.FillSelector ws, "B" & mod_App.SEL_ROW, mod_Config.ClassListSql()
    mod_App.FillSelector ws, "D" & mod_App.SEL_ROW, mod_Config.TermListSql()
End Sub

''' A whole class's standing on one screen. Read-only: the slip itself is a
''' document the app prints, and only one place should decide its layout.
'''
''' The qualification rules are the app's own, restated here because SQL is
''' where a whole class can be judged at once:
'''   fewer than the required subjects, a missing compulsory subject, no
'''   project work, or nothing at grade D or better.
Public Sub LoadResults()
    If Not mod_App.RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets("Results")

    Dim className As String, term As String
    className = Trim$(CStr(ws.Range("B" & mod_App.SEL_ROW).Value))
    term = Trim$(CStr(ws.Range("D" & mod_App.SEL_ROW).Value))
    If className = "" Or term = "" Then
        MsgBox "Pick a class and a term first.", vbExclamation, mod_Config.APP_TITLE
        Exit Sub
    End If

    mod_App.ClearBody ws, mod_App.BODY_ROW, mod_App.BODY_ROWS, 7

    Dim level As String
    level = mod_Config.ClassLevel(className)
    Dim termId As Long
    termId = CLng(mod_App.Num(mod_Config.TermId(term)))

    Dim minSubjects As Long, passGrade As String
    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT min_uce_subjects, uce_pass_grade FROM policy LIMIT 1", cols)
    minSubjects = 8
    passGrade = "D"
    If UBound(rows, 1) >= LBound(rows, 1) Then
        minSubjects = CLng(mod_App.Num(rows(1, 1)))
        passGrade = CStr(rows(1, 2))
    End If

    ' The threshold for the pass grade, read from the school's own bands
    ' rather than assumed — UNEB publishes no fixed percentages, so these are
    ' the school's numbers and only the school knows them.
    Dim passMark As Double
    passMark = 50
    rows = mod_SQLite.SQL_Query( _
        "SELECT gb.min_score FROM grade_bands gb JOIN grade_scales gs" & _
        "   ON gs.id = gb.scale_id" & _
        " WHERE gs.level = ? AND gs.active = 1 AND gb.name = ?", _
        cols, Array(level, passGrade))
    If UBound(rows, 1) >= LBound(rows, 1) Then passMark = mod_App.Num(rows(1, 1))

    Dim students As Variant
    students = mod_SQLite.SQL_Query( _
        "SELECT s.id, s.admission_no, s.name FROM students s" & _
        "  JOIN classes c ON c.id = s.class_id" & _
        " WHERE s.active = 1 AND c.name = ? ORDER BY s.name", cols, Array(className))
    If UBound(students, 1) < LBound(students, 1) Then Exit Sub

    Dim r As Long
    For r = 1 To Application.Min(UBound(students, 1), mod_App.BODY_ROWS)
        Dim sid As Long
        sid = CLng(mod_App.Num(students(r, 1)))

        ' The weighted mark per subject, done in SQL so a class of forty-five
        ' is one query rather than forty-five.
        Dim per As Variant
        per = mod_SQLite.SQL_Query( _
            "SELECT m.subject_id," & _
            "       SUM(x.avg_score * ac.weight) / SUM(ac.weight) AS mark" & _
            "  FROM (SELECT subject_id, component_id, AVG(score) AS avg_score" & _
            "          FROM marks WHERE student_id = ? AND term_id = ?" & _
            "         GROUP BY subject_id, component_id) x" & _
            "  JOIN marks m ON m.subject_id = x.subject_id" & _
            "  JOIN assessment_components ac ON ac.id = x.component_id" & _
            " WHERE m.student_id = ? AND m.term_id = ?" & _
            " GROUP BY m.subject_id", cols, Array(sid, termId, sid, termId))

        Dim subjectCount As Long, atPass As Long, total As Double, i As Long
        subjectCount = 0: atPass = 0: total = 0
        If UBound(per, 1) >= LBound(per, 1) Then
            subjectCount = UBound(per, 1)
            For i = 1 To subjectCount
                Dim mk As Double
                mk = mod_App.Num(per(i, 2))
                total = total + mk
                If mk >= passMark Then atPass = atPass + 1
            Next i
        End If

        Dim project As Variant, hasProject As Boolean, projectScore As String
        project = mod_SQLite.SQL_Query( _
            "SELECT score FROM project_work WHERE student_id = ? AND term_id = ?", _
            cols, Array(sid, termId))
        hasProject = (UBound(project, 1) >= LBound(project, 1))
        If hasProject Then projectScore = Format$(mod_App.Num(project(1, 1)), "0.#")

        Dim missing As Variant, missingNames As String
        missing = mod_SQLite.SQL_Query( _
            "SELECT sub.name FROM subjects sub" & _
            " WHERE sub.level = ? AND sub.compulsory = 1" & _
            "   AND sub.id NOT IN (SELECT subject_id FROM student_subjects" & _
            "                       WHERE student_id = ?) ORDER BY sub.name", _
            cols, Array(level, sid))
        If UBound(missing, 1) >= LBound(missing, 1) Then
            For i = 1 To UBound(missing, 1)
                If missingNames <> "" Then missingNames = missingNames & ", "
                missingNames = missingNames & CStr(missing(i, 1))
            Next i
        End If

        Dim why As String
        why = ""
        If level = "o" Then
            If subjectCount < minSubjects Then
                why = Append(why, "Sat fewer than the required subjects (" & _
                             subjectCount & " of " & minSubjects & ")")
            End If
            If missingNames <> "" Then
                why = Append(why, "Missing a compulsory subject: " & missingNames)
            End If
            If Not hasProject Then why = Append(why, "No Project Work score")
            If atPass = 0 Then why = Append(why, "Nothing at grade " & passGrade & _
                                            " or better")
        End If

        ws.Cells(mod_App.BODY_ROW - 1 + r, 1).Value = students(r, 2)
        ws.Cells(mod_App.BODY_ROW - 1 + r, 2).Value = students(r, 3)
        ws.Cells(mod_App.BODY_ROW - 1 + r, 3).Value = subjectCount
        ws.Cells(mod_App.BODY_ROW - 1 + r, 4).Value = IIf(hasProject, projectScore, "—")
        If subjectCount > 0 Then
            ws.Cells(mod_App.BODY_ROW - 1 + r, 5).Value = _
                Application.Round(total / subjectCount, 1)
        End If

        If level = "a" Then
            ' A-level qualification is a points question, not a rules
            ' question. Reporting a UCE rule on a UACE row would be nonsense.
            ws.Cells(mod_App.BODY_ROW - 1 + r, 6).Value = "A-level"
            ws.Cells(mod_App.BODY_ROW - 1 + r, 7).Value = _
                "Points are on the slip the app prints."
        ElseIf why = "" Then
            ws.Cells(mod_App.BODY_ROW - 1 + r, 6).Value = "Result 1"
            ws.Cells(mod_App.BODY_ROW - 1 + r, 6).Font.Color = RGB(20, 120, 60)
            ws.Cells(mod_App.BODY_ROW - 1 + r, 7).Value = "Qualified for the certificate"
        Else
            ws.Cells(mod_App.BODY_ROW - 1 + r, 6).Value = "Result 2"
            ws.Cells(mod_App.BODY_ROW - 1 + r, 6).Font.Color = RGB(180, 40, 40)
            ws.Cells(mod_App.BODY_ROW - 1 + r, 7).Value = why
        End If
    Next r
End Sub

Private Function Append(ByVal soFar As String, ByVal item As String) As String
    If soFar = "" Then
        Append = item
    Else
        Append = soFar & "; " & item
    End If
End Function

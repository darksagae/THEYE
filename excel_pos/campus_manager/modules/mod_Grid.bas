Attribute VB_Name = "mod_Grid"
Option Explicit

' ============================================================================
' The course register, and the progression sheet.
'
' A university mark is a mark **per assessment component** — the test, the
' assignment, the university examination — and the course total is computed
' from them by weight. The regulation is coursework 30-40% and examination at
' most 70%, and those weights are rows in the database, so the columns here
' are read from `assessment_components` rather than assumed.
'
' Three rules carried over from the app, each of which would quietly corrupt
' a transcript if broken here:
'
'   * **The total is computed, never typed.** It is written back to
'     `enrolments.score` exactly as recordComponentScore does, so the
'     transcript and this sheet cannot disagree.
'   * **A blank component is missing, not zero.** The weights re-normalise
'     over whatever has been entered, so a register with coursework in and
'     the examination still to come shows real coursework marks rather than a
'     column of apparent failures.
'   * **A mark outside 0..100 is refused**, and named, rather than clamped.
' ============================================================================

Private Const FIRST_MARK_COL As Long = 4   ' 1 = enrolment id, 2 = name, 3 = reg

Private mComponentIds() As Long
Private mComponentWeights() As Double
Private mComponentCount As Long
Private mEnrolmentIds() As Long
Private mRowCount As Long

Public Sub GoMarks()
    mod_App.ShowOnly mod_App.SH_MARKS
    If Not mod_App.RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_App.SH_MARKS)
    mod_App.FillSelector ws, "B" & mod_App.SEL_ROW, mod_Config.TermListSql()
    mod_App.FillSelector ws, "D" & mod_App.SEL_ROW, mod_Config.CourseListSql()
End Sub

' ------------------------------------------------------------------- load

Public Sub LoadMarks()
    If Not mod_App.RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_App.SH_MARKS)

    Dim semester As String, course As String
    semester = Trim$(CStr(ws.Range("B" & mod_App.SEL_ROW).Value))
    course = UCase$(Trim$(CStr(ws.Range("D" & mod_App.SEL_ROW).Value)))
    If semester = "" Or course = "" Then
        MsgBox "Pick a semester and a course first.", vbExclamation, _
               mod_Config.APP_TITLE
        Exit Sub
    End If

    ws.Range(ws.Cells(mod_App.HEAD_ROW, 1), _
             ws.Cells(mod_App.HEAD_ROW + mod_App.BODY_ROWS, 20)).ClearContents

    Dim cols() As String, comps As Variant
    comps = mod_SQLite.SQL_Query( _
        "SELECT id, name, weight FROM assessment_components ORDER BY sort_order", cols)
    If UBound(comps, 1) < LBound(comps, 1) Then
        MsgBox "No assessment components. Set the split on the app's " & _
               "Regulations screen first.", vbExclamation, mod_Config.APP_TITLE
        Exit Sub
    End If

    mComponentCount = UBound(comps, 1)
    ReDim mComponentIds(1 To mComponentCount)
    ReDim mComponentWeights(1 To mComponentCount)
    ws.Cells(mod_App.HEAD_ROW, 1).Value = "Enrolment"
    ws.Cells(mod_App.HEAD_ROW, 2).Value = "Student"
    ws.Cells(mod_App.HEAD_ROW, 3).Value = mod_Config.IdLabel()
    Dim i As Long
    For i = 1 To mComponentCount
        mComponentIds(i) = CLng(mod_App.Num(comps(i, 1)))
        mComponentWeights(i) = mod_App.Num(comps(i, 3))
        ws.Cells(mod_App.HEAD_ROW, FIRST_MARK_COL - 1 + i).Value = _
            CStr(comps(i, 2)) & " (" & Format$(mComponentWeights(i), "0.#") & "%)"
    Next i
    ' The two computed columns, marked as such: they are written by the Save,
    ' never typed, and the grid says so rather than inviting an override.
    ws.Cells(mod_App.HEAD_ROW, FIRST_MARK_COL + mComponentCount).Value = "Total"
    ws.Cells(mod_App.HEAD_ROW, FIRST_MARK_COL + mComponentCount + 1).Value = "Grade"
    ws.Cells(mod_App.HEAD_ROW, FIRST_MARK_COL + mComponentCount + 2).Value = "Attempt"

    Dim register As Variant
    register = mod_SQLite.SQL_Query( _
        "SELECT e.id, st.name, st.registration_no, e.attempt, e.score" & _
        "  FROM enrolments e" & _
        "  JOIN students st ON st.id = e.student_id" & _
        "  JOIN courses c ON c.id = e.course_id" & _
        "  JOIN semesters s ON s.id = e.semester_id" & _
        " WHERE c.code = ? AND s.name = ? ORDER BY st.name", _
        cols, Array(course, semester))
    If UBound(register, 1) < LBound(register, 1) Then
        MsgBox "Nobody is enrolled on " & course & " in " & semester & ".", _
               vbExclamation, mod_Config.APP_TITLE
        mRowCount = 0
        Exit Sub
    End If

    mRowCount = UBound(register, 1)
    ReDim mEnrolmentIds(1 To mRowCount)
    Dim r As Long
    For r = 1 To mRowCount
        mEnrolmentIds(r) = CLng(mod_App.Num(register(r, 1)))
        ws.Cells(mod_App.BODY_ROW - 1 + r, 1).Value = mEnrolmentIds(r)
        ws.Cells(mod_App.BODY_ROW - 1 + r, 2).Value = register(r, 2)
        ws.Cells(mod_App.BODY_ROW - 1 + r, 3).Value = register(r, 3)
        ' A retake is flagged, so nobody types last year's mark on this
        ' year's row.
        Dim attempt As Long
        attempt = CLng(mod_App.Num(register(r, 4)))
        ws.Cells(mod_App.BODY_ROW - 1 + r, FIRST_MARK_COL + mComponentCount + 2).Value = _
            IIf(attempt > 1, "retake " & attempt, "1")
    Next r

    Dim scores As Variant
    scores = mod_SQLite.SQL_Query( _
        "SELECT cs.enrolment_id, cs.component_id, cs.score" & _
        "  FROM component_scores cs" & _
        "  JOIN enrolments e ON e.id = cs.enrolment_id" & _
        "  JOIN courses c ON c.id = e.course_id" & _
        "  JOIN semesters s ON s.id = e.semester_id" & _
        " WHERE c.code = ? AND s.name = ?", cols, Array(course, semester))
    If UBound(scores, 1) >= LBound(scores, 1) Then
        For i = 1 To UBound(scores, 1)
            Dim rr As Long, cc As Long
            rr = RowOfEnrolment(CLng(mod_App.Num(scores(i, 1))))
            cc = ColOfComponent(CLng(mod_App.Num(scores(i, 2))))
            If rr > 0 And cc > 0 Then ws.Cells(rr, cc).Value = mod_App.Num(scores(i, 3))
        Next i
    End If

    Recompute
    ws.Range("H3").Value = mRowCount & " enrolled. Blank means not marked — " & _
        "the total re-normalises over whatever is entered."
End Sub

Private Function RowOfEnrolment(ByVal id As Long) As Long
    Dim r As Long
    For r = 1 To mRowCount
        If mEnrolmentIds(r) = id Then RowOfEnrolment = mod_App.BODY_ROW - 1 + r: Exit Function
    Next r
End Function

Private Function ColOfComponent(ByVal id As Long) As Long
    Dim i As Long
    For i = 1 To mComponentCount
        If mComponentIds(i) = id Then ColOfComponent = FIRST_MARK_COL - 1 + i: Exit Function
    Next i
End Function

''' The same rule as CampusDatabase.weightedTotal: weights re-normalise over
''' whatever is present, and nothing entered at all is blank rather than zero.
Private Function WeightedTotal(ByVal ws As Worksheet, ByVal r As Long) As Variant
    Dim weighted As Double, totalWeight As Double, i As Long
    For i = 1 To mComponentCount
        Dim v As Variant
        v = ws.Cells(r, FIRST_MARK_COL - 1 + i).Value
        If Not mod_App.IsBlank(v) Then
            weighted = weighted + mod_App.Num(v) * mComponentWeights(i)
            totalWeight = totalWeight + mComponentWeights(i)
        End If
    Next i
    If totalWeight = 0 Then
        WeightedTotal = Empty
    Else
        WeightedTotal = Application.Round(weighted / totalWeight, 2)
    End If
End Function

Public Sub Recompute()
    If mRowCount = 0 Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_App.SH_MARKS)

    Dim cols() As String, bands As Variant
    bands = mod_SQLite.SQL_Query( _
        "SELECT name, min_score FROM grade_bands ORDER BY sort_order", cols)

    Dim r As Long
    For r = 1 To mRowCount
        Dim row As Long
        row = mod_App.BODY_ROW - 1 + r
        Dim total As Variant
        total = WeightedTotal(ws, row)
        ws.Cells(row, FIRST_MARK_COL + mComponentCount).Value = total
        If IsEmpty(total) Then
            ws.Cells(row, FIRST_MARK_COL + mComponentCount + 1).Value = "—"
        Else
            ws.Cells(row, FIRST_MARK_COL + mComponentCount + 1).Value = _
                GradeFor(bands, CDbl(total))
        End If
    Next r
End Sub

Private Function GradeFor(ByVal bands As Variant, ByVal score As Double) As String
    If UBound(bands, 1) < LBound(bands, 1) Then GradeFor = "": Exit Function
    Dim i As Long
    For i = 1 To UBound(bands, 1)
        If score >= mod_App.Num(bands(i, 2)) Then
            GradeFor = CStr(bands(i, 1))
            Exit Function
        End If
    Next i
    GradeFor = CStr(bands(UBound(bands, 1), 1))
End Function

' ------------------------------------------------------------------- save

Public Sub SaveMarks()
    If Not mod_App.RequireSignedIn() Then Exit Sub
    If mRowCount = 0 Or mComponentCount = 0 Then
        MsgBox "Load a register first.", vbExclamation, mod_Config.APP_TITLE
        Exit Sub
    End If

    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_App.SH_MARKS)

    Dim saved As Long, cleared As Long, bad As Long, rejected As String
    Dim r As Long, i As Long
    For r = 1 To mRowCount
        Dim row As Long
        row = mod_App.BODY_ROW - 1 + r

        For i = 1 To mComponentCount
            Dim cell As Range
            Set cell = ws.Cells(row, FIRST_MARK_COL - 1 + i)

            If mod_App.IsBlank(cell.Value) Then
                If mod_SQLite.SQL_Exec( _
                    "DELETE FROM component_scores WHERE enrolment_id = ?" & _
                    " AND component_id = ?", _
                    Array(mEnrolmentIds(r), mComponentIds(i))) Then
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
                            ws.Cells(row, 2).Value & " — " & cell.Value
                    End If
                Else
                    If mod_SQLite.SQL_Exec( _
                        "INSERT INTO component_scores (enrolment_id," & _
                        " component_id, score) VALUES (?, ?, ?)" & _
                        " ON CONFLICT(enrolment_id, component_id)" & _
                        " DO UPDATE SET score = excluded.score", _
                        Array(mEnrolmentIds(r), mComponentIds(i), v)) Then
                        saved = saved + 1
                    End If
                End If
            End If
        Next i

        ' The enrolment's own total, recomputed from the components exactly
        ' as the app does. Writing it here is what keeps the transcript and
        ' this sheet from disagreeing.
        Dim total As Variant
        total = WeightedTotal(ws, row)
        If IsEmpty(total) Then
            mod_SQLite.SQL_Exec "UPDATE enrolments SET score = NULL WHERE id = ?", _
                                Array(mEnrolmentIds(r))
        Else
            mod_SQLite.SQL_Exec "UPDATE enrolments SET score = ? WHERE id = ?", _
                                Array(CDbl(total), mEnrolmentIds(r))
        End If
    Next r

    Recompute
    mod_App.Audit "marks-saved", saved & " component marks saved, " & _
                  cleared & " cleared"

    Dim msg As String
    msg = saved & " component marks saved, " & cleared & " cleared. Totals " & _
          "recomputed."
    If bad > 0 Then
        msg = msg & vbCrLf & vbCrLf & bad & " refused — a mark must be " & _
              "between 0 and 100:" & rejected
        If bad > 6 Then msg = msg & vbCrLf & "  ... and " & (bad - 6) & " more."
        MsgBox msg, vbExclamation, mod_Config.APP_TITLE
    Else
        MsgBox msg, vbInformation, mod_Config.APP_TITLE
    End If
End Sub

' ------------------------------------------------------------ progression

Public Sub GoProgression()
    mod_App.ShowOnly "Progression"
    If Not mod_App.RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets("Progression")
    mod_App.FillSelector ws, "B" & mod_App.SEL_ROW, mod_Config.TermListSql()
End Sub

''' Every student's standing at a semester, on one screen. Read-only.
'''
''' The rules are the app's own: three failures of the same course
''' discontinues, the second is a warning, and a CGPA below the threshold is
''' probationary progress. A student with a healthy CGPA and one failure is
''' neither — they are carrying a retake, and this says so.
Public Sub LoadProgression()
    If Not mod_App.RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets("Progression")

    Dim semester As String
    semester = Trim$(CStr(ws.Range("B" & mod_App.SEL_ROW).Value))
    If semester = "" Then
        MsgBox "Pick a semester first.", vbExclamation, mod_Config.APP_TITLE
        Exit Sub
    End If

    mod_App.ClearBody ws, mod_App.BODY_ROW, mod_App.BODY_ROWS, 8

    Dim cols() As String, rows As Variant
    Dim passMark As Double, probation As Double
    Dim failuresOut As Long, maxRetakes As Long
    passMark = 50: probation = 2#: failuresOut = 3: maxRetakes = 5
    rows = mod_SQLite.SQL_Query( _
        "SELECT pass_mark, probation_cgpa, failures_to_discontinue, max_retakes" & _
        "  FROM policy LIMIT 1", cols)
    If UBound(rows, 1) >= LBound(rows, 1) Then
        passMark = mod_App.Num(rows(1, 1))
        probation = mod_App.Num(rows(1, 2))
        failuresOut = CLng(mod_App.Num(rows(1, 3)))
        maxRetakes = CLng(mod_App.Num(rows(1, 4)))
    End If

    Dim sortKey As String
    rows = mod_SQLite.SQL_Query("SELECT sort_key FROM semesters WHERE name = ?", _
                               cols, Array(semester))
    If UBound(rows, 1) < LBound(rows, 1) Then Exit Sub
    sortKey = CStr(rows(1, 1))

    Dim students As Variant
    students = mod_SQLite.SQL_Query( _
        "SELECT DISTINCT st.id, st.registration_no, st.name," & _
        "       COALESCE(p.code, '')" & _
        "  FROM students st" & _
        "  LEFT JOIN programmes p ON p.id = st.programme_id" & _
        "  JOIN enrolments e ON e.student_id = st.id" & _
        "  JOIN semesters s ON s.id = e.semester_id" & _
        " WHERE st.active = 1 AND s.sort_key <= ? ORDER BY st.name", _
        cols, Array(sortKey))
    If UBound(students, 1) < LBound(students, 1) Then Exit Sub

    Dim r As Long
    For r = 1 To Application.Min(UBound(students, 1), mod_App.BODY_ROWS)
        Dim sid As Long, row As Long
        sid = CLng(mod_App.Num(students(r, 1)))
        row = mod_App.BODY_ROW - 1 + r

        ' CGPA over the counted attempt of each course, audited courses out.
        ' The "best attempt" rule is the app's default; a university on
        ' 'last' should read its transcripts in the app.
        Dim gpa As Variant
        ' The grade band is joined on *outside* the aggregating select. Put
        ' the lookup inside it, correlated on MAX(a.score), and SQLite
        ' refuses the whole statement with "misuse of aggregate function".
        gpa = mod_SQLite.SQL_Query( _
            "SELECT SUM(gb.points * b.credit_units) / SUM(b.credit_units)" & _
            "  FROM (SELECT c.id AS course_id, c.credit_units," & _
            "               MAX(a.score) AS best" & _
            "          FROM enrolments a" & _
            "          JOIN courses c ON c.id = a.course_id" & _
            "          JOIN semesters s ON s.id = a.semester_id" & _
            "         WHERE a.student_id = ? AND s.sort_key <= ?" & _
            "           AND a.score IS NOT NULL AND c.category != 'audited'" & _
            "         GROUP BY c.id) b" & _
            "  JOIN grade_bands gb ON gb.id = (" & _
            "       SELECT g2.id FROM grade_bands g2" & _
            "        WHERE g2.min_score <= b.best" & _
            "        ORDER BY g2.min_score DESC LIMIT 1)", _
            cols, Array(sid, sortKey))
        Dim cgpa As Double
        If UBound(gpa, 1) >= LBound(gpa, 1) Then cgpa = mod_App.Num(gpa(1, 1))

        Dim load As Variant, cu As Long
        load = mod_SQLite.SQL_Query( _
            "SELECT COALESCE(SUM(c.credit_units), 0) FROM enrolments e" & _
            "  JOIN courses c ON c.id = e.course_id" & _
            "  JOIN semesters s ON s.id = e.semester_id" & _
            " WHERE e.student_id = ? AND s.name = ? AND c.category != 'audited'", _
            cols, Array(sid, semester))
        If UBound(load, 1) >= LBound(load, 1) Then cu = CLng(mod_App.Num(load(1, 1)))

        ' Courses failed and not yet passed, and how many times each.
        Dim fails As Variant
        fails = mod_SQLite.SQL_Query( _
            "SELECT c.code, SUM(CASE WHEN e.score < ? THEN 1 ELSE 0 END) AS n," & _
            "       MAX(e.score) AS best" & _
            "  FROM enrolments e JOIN courses c ON c.id = e.course_id" & _
            "  JOIN semesters s ON s.id = e.semester_id" & _
            " WHERE e.student_id = ? AND s.sort_key <= ? AND e.score IS NOT NULL" & _
            " GROUP BY c.id HAVING n > 0", cols, Array(passMark, sid, sortKey))

        Dim carrying As Long, warned As String, gone As String, i As Long
        If UBound(fails, 1) >= LBound(fails, 1) Then
            For i = 1 To UBound(fails, 1)
                Dim n As Long
                n = CLng(mod_App.Num(fails(i, 2)))
                If n >= failuresOut Then
                    If gone = "" Then gone = CStr(fails(i, 1))
                ElseIf n = failuresOut - 1 Then
                    If warned <> "" Then warned = warned & ", "
                    warned = warned & CStr(fails(i, 1))
                End If
                If mod_App.Num(fails(i, 3)) < passMark Then carrying = carrying + 1
            Next i
        End If

        Dim standing As String, why As String
        If gone <> "" Then
            standing = "Discontinued"
            why = "Failed " & gone & " " & failuresOut & " times"
            ws.Cells(row, 7).Font.Color = RGB(180, 40, 40)
        ElseIf cgpa > 0 And cgpa < probation Then
            standing = "Probationary progress"
            why = "CGPA " & Format$(cgpa, "0.00") & " is below " & _
                  Format$(probation, "0.0")
            ws.Cells(row, 7).Font.Color = RGB(190, 120, 20)
        ElseIf carrying > 0 Then
            standing = "Progressing with retakes"
            why = "Carrying " & carrying & " retake" & IIf(carrying = 1, "", "s")
            If carrying > maxRetakes Then
                why = why & " — above the limit of " & maxRetakes & _
                      ", so they stay back to clear them"
            End If
            ws.Cells(row, 7).Font.Color = RGB(30, 80, 170)
        Else
            standing = "Normal progress"
            why = "Passed every course registered for"
            ws.Cells(row, 7).Font.Color = RGB(20, 120, 60)
        End If
        If warned <> "" Then
            why = why & ". Warning on " & warned & " — a " & failuresOut & _
                  IIf(failuresOut = 3, "rd", "th") & " failure discontinues"
        End If

        ws.Cells(row, 1).Value = students(r, 2)
        ws.Cells(row, 2).Value = students(r, 3)
        ws.Cells(row, 3).Value = students(r, 4)
        ws.Cells(row, 4).Value = Application.Round(cgpa, 2)
        ws.Cells(row, 5).Value = cu
        ws.Cells(row, 6).Value = carrying
        ws.Cells(row, 7).Value = standing
        ws.Cells(row, 8).Value = why
    Next r
End Sub

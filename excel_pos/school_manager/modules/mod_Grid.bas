Attribute VB_Name = "mod_Grid"
Option Explicit

' ============================================================================
' The mark grid — the reason this workbook exists.
'
' A primary teacher with a class of forty-five and eight subjects wants a
' grid, not a dialog per pupil. Load builds one: rows are pupils, columns are
' subjects, and Save writes the lot back.
'
' Two rules carried over from the app, because breaking either of them here
' would quietly corrupt a report card:
'
'   * **A blank cell is not marked.** It is not a zero. Clearing a cell
'     deletes the mark rather than storing 0, because an aggregate over the
'     best four subjects treats those two facts completely differently.
'   * **A mark outside 0..100 is refused**, and the row is reported rather
'     than silently clamped.
'
' In this product a mark is one number per pupil per subject per term. That
' is the simplest of the three shapes, and the reason secondary and campus
' have their own version of this file.
' ============================================================================

Private Const FIRST_SUBJECT_COL As Long = 4   ' 1 = id, 2 = name, 3 = admission

Private mSubjectIds() As Long
Private mSubjectCount As Long
Private mStudentIds() As Long
Private mStudentCount As Long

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
End Sub

' ------------------------------------------------------------------- load

Public Sub LoadMarks()
    If Not mod_App.RequireSignedIn() Then Exit Sub
    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_App.SH_MARKS)

    Dim className As String, term As String
    className = Trim$(CStr(ws.Range("B" & mod_App.SEL_ROW).Value))
    term = Trim$(CStr(ws.Range("D" & mod_App.SEL_ROW).Value))
    If className = "" Or term = "" Then
        MsgBox "Pick a class and a term first.", vbExclamation, mod_Config.APP_TITLE
        Exit Sub
    End If

    ' Wipe the whole grid, headers included: last time's subjects are not
    ' this time's, and a stale column heading over live marks is the worst
    ' possible failure here.
    ws.Range(ws.Cells(mod_App.HEAD_ROW, 1), _
             ws.Cells(mod_App.HEAD_ROW + mod_App.BODY_ROWS, 30)).ClearContents

    Dim cols() As String, subjects As Variant
    subjects = mod_SQLite.SQL_Query( _
        "SELECT id, name FROM subjects ORDER BY name", cols)
    If UBound(subjects, 1) < LBound(subjects, 1) Then
        MsgBox "No subjects yet. Add them in the app first.", vbExclamation, _
               mod_Config.APP_TITLE
        Exit Sub
    End If

    mSubjectCount = UBound(subjects, 1)
    ReDim mSubjectIds(1 To mSubjectCount)
    ws.Cells(mod_App.HEAD_ROW, 1).Value = "ID"
    ws.Cells(mod_App.HEAD_ROW, 2).Value = "Pupil"
    ws.Cells(mod_App.HEAD_ROW, 3).Value = mod_Config.IdLabel()
    Dim i As Long
    For i = 1 To mSubjectCount
        mSubjectIds(i) = CLng(mod_App.Num(subjects(i, 1)))
        ws.Cells(mod_App.HEAD_ROW, FIRST_SUBJECT_COL - 1 + i).Value = subjects(i, 2)
    Next i

    Dim pupils As Variant
    pupils = mod_SQLite.SQL_Query( _
        "SELECT s.id, s.name, s.admission_no FROM students s" & _
        "  JOIN classes c ON c.id = s.class_id" & _
        " WHERE s.active = 1 AND c.name = ? ORDER BY s.name", cols, Array(className))
    If UBound(pupils, 1) < LBound(pupils, 1) Then
        MsgBox "Nobody is in " & className & ".", vbExclamation, mod_Config.APP_TITLE
        mStudentCount = 0
        Exit Sub
    End If

    mStudentCount = UBound(pupils, 1)
    ReDim mStudentIds(1 To mStudentCount)
    Dim r As Long
    For r = 1 To mStudentCount
        mStudentIds(r) = CLng(mod_App.Num(pupils(r, 1)))
        ws.Cells(mod_App.BODY_ROW - 1 + r, 1).Value = mStudentIds(r)
        ws.Cells(mod_App.BODY_ROW - 1 + r, 2).Value = pupils(r, 2)
        ws.Cells(mod_App.BODY_ROW - 1 + r, 3).Value = pupils(r, 3)
    Next r

    ' Marks for the whole class in one query rather than one per pupil per
    ' subject: forty-five pupils across eight subjects is 360 round trips the
    ' other way, and it is noticeable.
    Dim marks As Variant
    marks = mod_SQLite.SQL_Query( _
        "SELECT m.student_id, m.subject_id, m.score FROM marks m" & _
        "  JOIN students s ON s.id = m.student_id" & _
        "  JOIN classes c ON c.id = s.class_id" & _
        " WHERE c.name = ? AND m.term = ?", cols, Array(className, term))

    If UBound(marks, 1) >= LBound(marks, 1) Then
        For i = 1 To UBound(marks, 1)
            Dim rr As Long, cc As Long
            rr = RowOfStudent(CLng(mod_App.Num(marks(i, 1))))
            cc = ColOfSubject(CLng(mod_App.Num(marks(i, 2))))
            If rr > 0 And cc > 0 Then
                ws.Cells(rr, cc).Value = mod_App.Num(marks(i, 3))
            End If
        Next i
    End If

    ws.Range("H3").Value = mStudentCount & " pupils, " & mSubjectCount & _
                           " subjects. Blank means not marked."
End Sub

Private Function RowOfStudent(ByVal id As Long) As Long
    Dim r As Long
    For r = 1 To mStudentCount
        If mStudentIds(r) = id Then RowOfStudent = mod_App.BODY_ROW - 1 + r: Exit Function
    Next r
End Function

Private Function ColOfSubject(ByVal id As Long) As Long
    Dim i As Long
    For i = 1 To mSubjectCount
        If mSubjectIds(i) = id Then ColOfSubject = FIRST_SUBJECT_COL - 1 + i: Exit Function
    Next i
End Function

' ------------------------------------------------------------------- save

Public Sub SaveMarks()
    If Not mod_App.RequireSignedIn() Then Exit Sub
    If mStudentCount = 0 Or mSubjectCount = 0 Then
        MsgBox "Load a class first.", vbExclamation, mod_Config.APP_TITLE
        Exit Sub
    End If

    Dim ws As Worksheet
    Set ws = ThisWorkbook.Worksheets(mod_App.SH_MARKS)
    Dim term As String
    term = Trim$(CStr(ws.Range("D" & mod_App.SEL_ROW).Value))
    If term = "" Then
        MsgBox "Pick a term first.", vbExclamation, mod_Config.APP_TITLE
        Exit Sub
    End If

    Dim saved As Long, cleared As Long, rejected As String, bad As Long
    Dim r As Long, i As Long
    For r = 1 To mStudentCount
        For i = 1 To mSubjectCount
            Dim cell As Range
            Set cell = ws.Cells(mod_App.BODY_ROW - 1 + r, FIRST_SUBJECT_COL - 1 + i)

            If mod_App.IsBlank(cell.Value) Then
                ' Deleted, not zeroed. "Not marked yet" and "scored nothing"
                ' are different facts and the aggregate treats them
                ' differently.
                If mod_SQLite.SQL_Exec( _
                    "DELETE FROM marks WHERE student_id = ? AND subject_id = ?" & _
                    " AND term = ?", _
                    Array(mStudentIds(r), mSubjectIds(i), term)) Then
                    cleared = cleared + 1
                End If
            Else
                Dim v As Double
                v = mod_App.Num(cell.Value)
                If v < 0 Or v > 100 Then
                    bad = bad + 1
                    If bad <= 6 Then
                        rejected = rejected & vbCrLf & "  " & cell.Address(False, False) & _
                                   "  " & ws.Cells(mod_App.BODY_ROW - 1 + r, 2).Value & _
                                   " — " & cell.Value
                    End If
                Else
                    ' The app's own UNIQUE(student, subject, term) makes this
                    ' an upsert without needing to ask what is already there.
                    If mod_SQLite.SQL_Exec( _
                        "INSERT INTO marks (student_id, subject_id, term, score)" & _
                        " VALUES (?, ?, ?, ?)" & _
                        " ON CONFLICT(student_id, subject_id, term)" & _
                        " DO UPDATE SET score = excluded.score", _
                        Array(mStudentIds(r), mSubjectIds(i), term, v)) Then
                        saved = saved + 1
                    End If
                End If
            End If
        Next i
    Next r

    mod_App.Audit "marks-saved", term & ": " & saved & " saved, " & cleared & " cleared"

    Dim msg As String
    msg = saved & " marks saved, " & cleared & " cleared."
    If bad > 0 Then
        msg = msg & vbCrLf & vbCrLf & bad & " refused — a mark must be between " & _
              "0 and 100:" & rejected
        If bad > 6 Then msg = msg & vbCrLf & "  ... and " & (bad - 6) & " more."
        MsgBox msg, vbExclamation, mod_Config.APP_TITLE
    Else
        MsgBox msg, vbInformation, mod_Config.APP_TITLE
    End If
End Sub

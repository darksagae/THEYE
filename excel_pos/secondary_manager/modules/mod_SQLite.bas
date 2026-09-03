Attribute VB_Name = "mod_SQLite"
Option Explicit

' ============================================================================
' Low-level wrapper around winsqlite3.dll -- the SQLite engine built into
' Windows 10/11 (used internally by UWP apps). No install, no bundled DLL:
' this reads/writes secondary.db in place, the same file the Secondary Management
' desktop app uses.
'
' Byte-identical across every THEYE Excel companion apart from this comment.
'
' Uses the *16 (UTF-16) variants of the SQLite C API throughout, because
' VBA strings are natively UTF-16 (BSTR) -- this avoids all ANSI/UTF-8
' byte-conversion code, which is where most hand-rolled VBA+SQLite wrappers
' go wrong.
'
' UNTESTED: written from the documented SQLite C API and known VBA/WinAPI
' interop patterns, but there is no Excel available to run this against in
' the environment that wrote it. Expect to debug real errors on first run.
' ============================================================================

Private Const SQLITE_OK As Long = 0
Private Const SQLITE_ROW As Long = 100
Private Const SQLITE_DONE As Long = 101
Private Const SQLITE_OPEN_READWRITE As Long = &H2
Private Const SQLITE_OPEN_CREATE As Long = &H4

' SQLITE_TRANSIENT: tells SQLite to copy the bound text immediately, since
' the VBA string behind our pointer can move/be freed right after the call.
Private Const SQLITE_TRANSIENT As LongPtr = -1

#If VBA7 Then
    Private Declare PtrSafe Function sqlite3_open_v2 Lib "winsqlite3.dll" _
        (ByVal filename As LongPtr, ByRef ppDb As LongPtr, ByVal flags As Long, ByVal zVfs As LongPtr) As Long
    Private Declare PtrSafe Function sqlite3_close Lib "winsqlite3.dll" (ByVal db As LongPtr) As Long
    Private Declare PtrSafe Function sqlite3_prepare16_v2 Lib "winsqlite3.dll" _
        (ByVal db As LongPtr, ByVal zSql As LongPtr, ByVal nByte As Long, ByRef ppStmt As LongPtr, ByRef pzTail As LongPtr) As Long
    Private Declare PtrSafe Function sqlite3_step Lib "winsqlite3.dll" (ByVal stmt As LongPtr) As Long
    Private Declare PtrSafe Function sqlite3_finalize Lib "winsqlite3.dll" (ByVal stmt As LongPtr) As Long
    Private Declare PtrSafe Function sqlite3_reset Lib "winsqlite3.dll" (ByVal stmt As LongPtr) As Long
    Private Declare PtrSafe Function sqlite3_column_count Lib "winsqlite3.dll" (ByVal stmt As LongPtr) As Long
    Private Declare PtrSafe Function sqlite3_column_name16 Lib "winsqlite3.dll" (ByVal stmt As LongPtr, ByVal iCol As Long) As LongPtr
    Private Declare PtrSafe Function sqlite3_column_text16 Lib "winsqlite3.dll" (ByVal stmt As LongPtr, ByVal iCol As Long) As LongPtr
    Private Declare PtrSafe Function sqlite3_column_type Lib "winsqlite3.dll" (ByVal stmt As LongPtr, ByVal iCol As Long) As Long
    Private Declare PtrSafe Function sqlite3_bind_text16 Lib "winsqlite3.dll" _
        (ByVal stmt As LongPtr, ByVal iCol As Long, ByVal zText As LongPtr, ByVal nBytes As Long, ByVal destructor As LongPtr) As Long
    Private Declare PtrSafe Function sqlite3_bind_double Lib "winsqlite3.dll" (ByVal stmt As LongPtr, ByVal iCol As Long, ByVal val As Double) As Long
    Private Declare PtrSafe Function sqlite3_bind_int Lib "winsqlite3.dll" (ByVal stmt As LongPtr, ByVal iCol As Long, ByVal val As Long) As Long
    Private Declare PtrSafe Function sqlite3_bind_null Lib "winsqlite3.dll" (ByVal stmt As LongPtr, ByVal iCol As Long) As Long
    Private Declare PtrSafe Function sqlite3_errmsg16 Lib "winsqlite3.dll" (ByVal db As LongPtr) As LongPtr
    Private Declare PtrSafe Function sqlite3_last_insert_rowid Lib "winsqlite3.dll" (ByVal db As LongPtr) As LongLong
    Private Declare PtrSafe Function lstrlenW Lib "kernel32" (ByVal lpString As LongPtr) As Long
    Private Declare PtrSafe Sub CopyMemory Lib "kernel32" Alias "RtlMoveMemory" (ByVal Destination As LongPtr, ByVal Source As LongPtr, ByVal length As LongPtr)
#Else
    Private Declare Function sqlite3_open_v2 Lib "winsqlite3.dll" _
        (ByVal filename As Long, ByRef ppDb As Long, ByVal flags As Long, ByVal zVfs As Long) As Long
    Private Declare Function sqlite3_close Lib "winsqlite3.dll" (ByVal db As Long) As Long
    Private Declare Function sqlite3_prepare16_v2 Lib "winsqlite3.dll" _
        (ByVal db As Long, ByVal zSql As Long, ByVal nByte As Long, ByRef ppStmt As Long, ByRef pzTail As Long) As Long
    Private Declare Function sqlite3_step Lib "winsqlite3.dll" (ByVal stmt As Long) As Long
    Private Declare Function sqlite3_finalize Lib "winsqlite3.dll" (ByVal stmt As Long) As Long
    Private Declare Function sqlite3_reset Lib "winsqlite3.dll" (ByVal stmt As Long) As Long
    Private Declare Function sqlite3_column_count Lib "winsqlite3.dll" (ByVal stmt As Long) As Long
    Private Declare Function sqlite3_column_name16 Lib "winsqlite3.dll" (ByVal stmt As Long, ByVal iCol As Long) As Long
    Private Declare Function sqlite3_column_text16 Lib "winsqlite3.dll" (ByVal stmt As Long, ByVal iCol As Long) As Long
    Private Declare Function sqlite3_column_type Lib "winsqlite3.dll" (ByVal stmt As Long, ByVal iCol As Long) As Long
    Private Declare Function sqlite3_bind_text16 Lib "winsqlite3.dll" _
        (ByVal stmt As Long, ByVal iCol As Long, ByVal zText As Long, ByVal nBytes As Long, ByVal destructor As Long) As Long
    Private Declare Function sqlite3_bind_double Lib "winsqlite3.dll" (ByVal stmt As Long, ByVal iCol As Long, ByVal val As Double) As Long
    Private Declare Function sqlite3_bind_int Lib "winsqlite3.dll" (ByVal stmt As Long, ByVal iCol As Long, ByVal val As Long) As Long
    Private Declare Function sqlite3_bind_null Lib "winsqlite3.dll" (ByVal stmt As Long, ByVal iCol As Long) As Long
    Private Declare Function sqlite3_errmsg16 Lib "winsqlite3.dll" (ByVal db As Long) As Long
    Private Declare Function sqlite3_last_insert_rowid Lib "winsqlite3.dll" (ByVal db As Long) As Long
    Private Declare Function lstrlenW Lib "kernel32" (ByVal lpString As Long) As Long
    Private Declare Sub CopyMemory Lib "kernel32" Alias "RtlMoveMemory" (ByVal Destination As Long, ByVal Source As Long, ByVal length As Long)
#End If

Private mDb As LongPtr
Private mIsOpen As Boolean

' -- Pointer/string helpers ---------------------------------------------

Private Function PtrToStr(ByVal p As LongPtr) As String
    Dim n As Long
    If p = 0 Then
        PtrToStr = ""
        Exit Function
    End If
    n = lstrlenW(p)
    If n = 0 Then
        PtrToStr = ""
        Exit Function
    End If
    Dim buf As String
    buf = String$(n, vbNullChar)
    CopyMemory StrPtr(buf), p, CLngPtr(n) * 2
    PtrToStr = buf
End Function

' -- Connection -----------------------------------------------------------

''' Opens (or creates) the database file at fullPath. Call once per session;
''' keep calling SQL_Query/SQL_Exec afterwards, then SQL_Close when done.
Public Function SQL_Open(ByVal fullPath As String) As Boolean
    If mIsOpen Then SQL_Close
    Dim rc As Long
    rc = sqlite3_open_v2(StrPtr(fullPath), mDb, SQLITE_OPEN_READWRITE Or SQLITE_OPEN_CREATE, 0)
    mIsOpen = (rc = SQLITE_OK)
    SQL_Open = mIsOpen
    If Not mIsOpen Then
        MsgBox "Could not open database at:" & vbCrLf & fullPath & vbCrLf & vbCrLf & _
               "SQLite error code: " & rc, vbCritical, "Database error"
    End If
End Function

Public Sub SQL_Close()
    If mIsOpen Then
        sqlite3_close mDb
        mIsOpen = False
    End If
End Sub

Public Function SQL_IsOpen() As Boolean
    SQL_IsOpen = mIsOpen
End Function

Public Function SQL_LastError() As String
    SQL_LastError = PtrToStr(sqlite3_errmsg16(mDb))
End Function

Public Function SQL_LastInsertId() As LongLong
    SQL_LastInsertId = sqlite3_last_insert_rowid(mDb)
End Function

' -- Statement binding ------------------------------------------------------
' params is a 0-based Variant array of String/Double/Long/Empty(=NULL), bound
' in order to "?" placeholders in the SQL text.

Private Function BindParams(ByVal stmt As LongPtr, ByVal params As Variant) As Boolean
    Dim i As Long
    If IsMissing(params) Or IsEmpty(params) Then
        BindParams = True
        Exit Function
    End If
    For i = LBound(params) To UBound(params)
        Dim idx As Long
        idx = i - LBound(params) + 1
        Select Case VarType(params(i))
            Case vbString
                Dim s As String
                s = CStr(params(i))
                sqlite3_bind_text16 stmt, idx, StrPtr(s), Len(s) * 2, SQLITE_TRANSIENT
            Case vbDouble, vbSingle, vbCurrency, vbDecimal
                sqlite3_bind_double stmt, idx, CDbl(params(i))
            Case vbInteger, vbLong, vbByte
                sqlite3_bind_int stmt, idx, CLng(params(i))
            Case vbEmpty, vbNull
                sqlite3_bind_null stmt, idx
            Case Else
                Dim s2 As String
                s2 = CStr(params(i))
                sqlite3_bind_text16 stmt, idx, StrPtr(s2), Len(s2) * 2, SQLITE_TRANSIENT
        End Select
    Next i
    BindParams = True
End Function

' -- Exec (INSERT/UPDATE/DELETE/DDL, no result set) -------------------------

Public Function SQL_Exec(ByVal sql As String, Optional ByVal params As Variant) As Boolean
    Dim stmt As LongPtr, tail As LongPtr, rc As Long
    rc = sqlite3_prepare16_v2(mDb, StrPtr(sql), -1, stmt, tail)
    If rc <> SQLITE_OK Then
        MsgBox "SQL prepare failed:" & vbCrLf & sql & vbCrLf & SQL_LastError(), vbCritical, "Database error"
        SQL_Exec = False
        Exit Function
    End If
    BindParams stmt, params
    rc = sqlite3_step(stmt)
    sqlite3_finalize stmt
    If rc <> SQLITE_DONE And rc <> SQLITE_ROW Then
        MsgBox "SQL exec failed:" & vbCrLf & sql & vbCrLf & SQL_LastError(), vbCritical, "Database error"
        SQL_Exec = False
        Exit Function
    End If
    SQL_Exec = True
End Function

' -- Query (SELECT) ----------------------------------------------------------
' Returns a 2D Variant array: rows 1..N, columns 1..cols, row 0 unused.
' Column names are returned via ByRef colNames (1-based array of String).
' Returns an "empty" 0x0 array (UBound < LBound) if there are no rows.

Public Function SQL_Query(ByVal sql As String, ByRef colNames() As String, Optional ByVal params As Variant) As Variant
    Dim stmt As LongPtr, tail As LongPtr, rc As Long
    rc = sqlite3_prepare16_v2(mDb, StrPtr(sql), -1, stmt, tail)
    If rc <> SQLITE_OK Then
        MsgBox "SQL prepare failed:" & vbCrLf & sql & vbCrLf & SQL_LastError(), vbCritical, "Database error"
        SQL_Query = Array()
        Exit Function
    End If
    BindParams stmt, params

    Dim colCount As Long
    colCount = sqlite3_column_count(stmt)
    ReDim colNames(1 To colCount)
    Dim c As Long
    For c = 1 To colCount
        colNames(c) = PtrToStr(sqlite3_column_name16(stmt, c - 1))
    Next c

    Dim rows As Collection
    Set rows = New Collection
    rc = sqlite3_step(stmt)
    Do While rc = SQLITE_ROW
        Dim rowArr() As Variant
        ReDim rowArr(1 To colCount)
        For c = 1 To colCount
            rowArr(c) = PtrToStr(sqlite3_column_text16(stmt, c - 1))
        Next c
        rows.Add rowArr
        rc = sqlite3_step(stmt)
    Loop
    sqlite3_finalize stmt

    If rows.Count = 0 Then
        Dim empty2D(1 To 0, 1 To 1) As Variant
        SQL_Query = empty2D
        Exit Function
    End If

    Dim result() As Variant
    ReDim result(1 To rows.Count, 1 To colCount)
    Dim r As Long
    For r = 1 To rows.Count
        Dim thisRow As Variant
        thisRow = rows(r)
        For c = 1 To colCount
            result(r, c) = thisRow(c)
        Next c
    Next r
    SQL_Query = result
End Function

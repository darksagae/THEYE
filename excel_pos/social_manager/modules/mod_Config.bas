Attribute VB_Name = "mod_Config"
Option Explicit

' ============================================================================
' Everything specific to Social Manager. mod_App, mod_SQLite and mod_Paths
' are byte-identical across the four manager companions; this file is where
' they differ.
'
' NO MONEY ANYWHERE. This product calls Ledger.configure so the shared
' Settings, Staff and Audit screens have a ledger to talk to, but it never
' calls Ledger.post — it takes no money at all. So there is no desk and no
' Books sheet, and the dashboard counts posts rather than shillings.
'
' THE SCHEDULE IS ONE ROW PER TARGET, NOT PER POST. A post going to four
' channels is four rows, because a caption, a time and a status all belong to
' the target rather than the post: the same words go out to Instagram at nine
' and to Facebook at noon, and one of them can fail while the others do not.
' A row per post could not say that.
'
' CHANNELS IS READ-ONLY AND MUST STAY THAT WAY. That table holds the OAuth
' account linkage — external_id, worker_ref, token_state, expiry. It is
' written by the connect flow and by the worker, and a workbook that could
' write it would be a workbook that could quietly point an account somewhere
' else. It is here to be looked at.
' ============================================================================

Public Const APP_TITLE As String = "Social Manager"
Public Const PRODUCT_FOLDER As String = "SocialManager"
Public Const DB_FILE As String = "social.db"
Public Const RECEIPT_PREFIX As String = "SOC"
Public Const ENTRY_TYPE As String = "none"
Public Const ENTRY_MEMO As String = ""

' ---------------------------------------------------------------- dashboard

Public Function DashboardSql() As String
    DashboardSql = _
        "SELECT " & _
        " (SELECT COUNT(*) FROM posts)," & _
        " (SELECT COUNT(*) FROM channels WHERE active = 1)," & _
        " (SELECT COUNT(*) FROM targets WHERE status = 'scheduled')," & _
        " (SELECT COUNT(*) FROM targets WHERE status = 'failed')," & _
        " (SELECT COUNT(*) FROM targets WHERE status = 'sent')," & _
        " (SELECT COUNT(*) FROM channels" & _
        "    WHERE active = 1 AND token_state <> 'live')"
End Function

Public Function RecentColumnCount() As Long
    RecentColumnCount = 6
End Function

''' What is going out next, soonest first — which is the question somebody
''' opening this actually has.
Public Function RecentSql() As String
    RecentSql = _
        "SELECT COALESCE(NULLIF(p.title, ''), substr(p.body, 1, 40))," & _
        "       c.platform, c.handle, substr(t.scheduled_for, 1, 16)," & _
        "       t.status, t.attempts" & _
        "  FROM targets t" & _
        "  JOIN posts p ON p.id = t.post_id" & _
        "  JOIN channels c ON c.id = t.channel_id" & _
        " WHERE t.status IN ('scheduled', 'queued', 'failed')" & _
        " ORDER BY t.scheduled_for LIMIT 14"
End Function

' --------------------------------------------------------------- the desk

Public Function HasDesk() As Boolean
    HasDesk = False
End Function

Public Function DeskSheet() As String
    DeskSheet = ""
End Function

Public Function DeskRefLabel() As String
    DeskRefLabel = ""
End Function

Public Function DeskColumnCount() As Long
    DeskColumnCount = 0
End Function

Public Function DeskRowsSql() As String
    DeskRowsSql = ""
End Function

Public Function DeskRowsParams(ByVal scope As String) As Variant
    DeskRowsParams = Array()
End Function

Public Function DeskLookupSql() As String
    DeskLookupSql = ""
End Function

Public Function PaymentInsertSql() As String
    PaymentInsertSql = ""
End Function

Public Function PaymentInsertParams(ByVal subjectId As Long, ByVal receipt As String, _
                                    ByVal amount As Double, ByVal method As String, _
                                    ByVal operator As String) As Variant
    PaymentInsertParams = Array()
End Function

Public Function ReceiptCountSql() As String
    ReceiptCountSql = ""
End Function

' -------------------------------------------------------------- the grids

Public Function GridCount() As Long
    GridCount = 4
End Function

Public Function GridSheet(ByVal i As Long) As String
    Select Case i
        Case 1: GridSheet = "Schedule"
        Case 2: GridSheet = "Posts"
        Case 3: GridSheet = "Channels"
        Case 4: GridSheet = "Media"
    End Select
End Function

Public Function GridColumns(ByVal i As Long) As Long
    Select Case i
        Case 1: GridColumns = 7
        Case 2: GridColumns = 6
        Case 3: GridColumns = 7
        Case 4: GridColumns = 8
    End Select
End Function

Public Function GridRequired(ByVal i As Long) As Variant
    Select Case i
        Case 1: GridRequired = Array(2)
        Case 2: GridRequired = Array(2)
        Case 3: GridRequired = Array(2)
        Case 4: GridRequired = Array(2)
    End Select
End Function

Public Function GridSelect(ByVal i As Long) As String
    Select Case i
        Case 1: GridSelect = ScheduleSql()
        Case 2: GridSelect = PostsSql()
        Case 3: GridSelect = ChannelsSql()
        Case 4: GridSelect = MediaSql()
    End Select
End Function

Public Function GridSelectParams(ByVal i As Long) As Variant
    GridSelectParams = Array()
End Function

''' Schedule is UPDATE-only: a target exists because a post was aimed at a
''' channel, and creating that pairing means resolving a post title (which is
''' not unique, and is often empty) and a handle to two ids. Getting that
''' wrong would silently schedule the right words at the wrong account.
'''
''' Channels and Media have neither. Channels holds the account linkage;
''' Media rows describe a file on disk with its size, dimensions and hash,
''' and a row typed in Excel would describe a file that is not there.
Public Function GridInsert(ByVal i As Long) As String
    Select Case i
        Case 2: GridInsert = PostAddSql()
    End Select
End Function

Public Function GridInsertParams(ByVal i As Long, ByVal ws As Worksheet, _
                                 ByVal r As Long) As Variant
    Select Case i
        Case 2: GridInsertParams = PostAddParams(ws, r)
        Case Else: GridInsertParams = Array()
    End Select
End Function

Public Function GridUpdate(ByVal i As Long) As String
    Select Case i
        Case 1: GridUpdate = ScheduleSaveSql()
        Case 2: GridUpdate = PostSaveSql()
    End Select
End Function

Public Function GridUpdateParams(ByVal i As Long, ByVal ws As Worksheet, _
                                 ByVal r As Long) As Variant
    Select Case i
        Case 1: GridUpdateParams = ScheduleSaveParams(ws, r)
        Case 2: GridUpdateParams = PostSaveParams(ws, r)
        Case Else: GridUpdateParams = Array()
    End Select
End Function

Public Sub FillGridSelectors(ByVal i As Long)
    ' Nothing to fill: the two writable columns on Schedule are free text and
    ' a time, and Posts names nothing in another table.
End Sub

' --------------------------------------------------------------- schedule

''' One row per target. The post's words are shown for context and cannot be
''' edited here — Posts is where they live.
Public Function ScheduleSql() As String
    ScheduleSql = _
        "SELECT t.id, COALESCE(NULLIF(p.title, ''), substr(p.body, 1, 40))," & _
        "       c.platform || ' · ' || c.handle, t.caption," & _
        "       COALESCE(t.scheduled_for, ''), t.status," & _
        "       COALESCE(NULLIF(t.last_error, ''), '')" & _
        "  FROM targets t" & _
        "  JOIN posts p ON p.id = t.post_id" & _
        "  JOIN channels c ON c.id = t.channel_id" & _
        " ORDER BY COALESCE(t.scheduled_for, '9999'), t.id"
End Function

''' Caption, time and status only. `attempts`, `external_post_id`,
''' `idempotency_key`, `worker_job_id` and `sent_at` belong to the worker and
''' are never written from here — overwriting an idempotency key is how the
''' same photograph gets posted twice.
Public Function ScheduleSaveSql() As String
    ScheduleSaveSql = _
        "UPDATE targets SET caption = ?, scheduled_for = ?, status = ?" & _
        " WHERE id = ?"
End Function

Public Function ScheduleSaveParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    ScheduleSaveParams = Array( _
        CStr(ws.Cells(r, 4).Value), _
        ScheduledFor(ws.Cells(r, 5).Value), _
        TargetStatus(ws.Cells(r, 6).Value), _
        CLng(mod_App.Num(ws.Cells(r, 1).Value)))
End Function

''' NULL rather than "" for an unscheduled target: the column is nullable and
''' the worker treats NULL as "not due", where an empty string sorts as a
''' time that has already passed.
Private Function ScheduledFor(ByVal v As Variant) As Variant
    If mod_App.IsBlank(v) Then
        ScheduledFor = Empty
    Else
        ScheduledFor = Trim$(CStr(v))
    End If
End Function

''' Only the states a person can sensibly put a target into by hand. Anything
''' the worker owns — queued, sending, sent, failed — is left exactly as it
''' was found, because a target marked 'sent' by hand is a post nobody will
''' ever send.
Private Function TargetStatus(ByVal v As Variant) As String
    Select Case LCase$(Trim$(CStr(v)))
        Case "draft": TargetStatus = "draft"
        Case "scheduled": TargetStatus = "scheduled"
        Case "cancelled", "canceled": TargetStatus = "cancelled"
        Case Else: TargetStatus = LCase$(Trim$(CStr(v)))
    End Select
End Function

' ------------------------------------------------------------------ posts

Public Function PostsSql() As String
    PostsSql = _
        "SELECT id, title, body, status, substr(created_at, 1, 16), created_by" & _
        "  FROM posts ORDER BY id DESC"
End Function

Public Function PostAddSql() As String
    PostAddSql = _
        "INSERT INTO posts (title, body, status, created_at, created_by)" & _
        " VALUES (?, ?, ?, ?, ?)"
End Function

Public Function PostAddParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    PostAddParams = Array( _
        CStr(ws.Cells(r, 2).Value), _
        CStr(ws.Cells(r, 3).Value), _
        PostStatus(ws.Cells(r, 4).Value), _
        mod_App.IsoNow(), _
        mod_App.CurrentUser())
End Function

''' `created_at` and `created_by` are not updated: they record who wrote the
''' post and when, and editing the words later does not change either.
Public Function PostSaveSql() As String
    PostSaveSql = "UPDATE posts SET title = ?, body = ?, status = ? WHERE id = ?"
End Function

Public Function PostSaveParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    PostSaveParams = Array( _
        CStr(ws.Cells(r, 2).Value), _
        CStr(ws.Cells(r, 3).Value), _
        PostStatus(ws.Cells(r, 4).Value), _
        CLng(mod_App.Num(ws.Cells(r, 1).Value)))
End Function

Private Function PostStatus(ByVal v As Variant) As String
    If mod_App.IsBlank(v) Then
        PostStatus = "draft"
    Else
        PostStatus = LCase$(Trim$(CStr(v)))
    End If
End Function

' ------------------------------------------------------- channels (read)

''' No token, no worker_ref, no external_id. Not because they would not fit,
''' but because a credential that is never put on a sheet cannot be copied
''' off one.
Public Function ChannelsSql() As String
    ChannelsSql = _
        "SELECT id, platform, handle, display_name, token_state," & _
        "       COALESCE(expires_at, ''), active" & _
        "  FROM channels ORDER BY platform, handle"
End Function

' ---------------------------------------------------------- media (read)

Public Function MediaSql() As String
    MediaSql = _
        "SELECT id, filename, path, is_video, bytes, width, height," & _
        "       substr(added_at, 1, 16)" & _
        "  FROM media ORDER BY id DESC"
End Function

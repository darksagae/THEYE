Attribute VB_Name = "mod_Config"
Option Explicit

' ============================================================================
' Everything specific to Property Management. mod_App, mod_SQLite and
' mod_Paths are byte-identical across the four manager companions; this file
' is where they differ.
'
' This is the one of the four with a money desk. Rent is where a landlord
' genuinely does sit with a list of leases and mark off who has paid, and the
' app's own rule for it is a plain two-leg entry with nothing computed — so
' reproducing it here is safe in a way that a gym renewal (which moves an
' expiry date) or a restaurant ticket (being settled at a live till in the
' next room) would not be.
'
' A note on the balance columns. `rent_payments` carries no period, so a
' payment cannot be attributed to a month. Charged and Paid are therefore
' both lifetime figures and the selector filters by PROPERTY, not by period —
' filtering charges by month against unfiltered payments would produce a
' balance that looks authoritative and is wrong.
' ============================================================================

Public Const APP_TITLE As String = "Property Management"
Public Const PRODUCT_FOLDER As String = "PropertyManager"
Public Const DB_FILE As String = "property.db"
Public Const RECEIPT_PREFIX As String = "RNT"
Public Const ENTRY_TYPE As String = "rent"
Public Const ENTRY_MEMO As String = "Rent received"

' ---------------------------------------------------------------- dashboard

Public Function DashboardSql() As String
    DashboardSql = _
        "SELECT " & _
        " (SELECT COUNT(*) FROM properties)," & _
        " (SELECT COUNT(*) FROM units)," & _
        " (SELECT COUNT(*) FROM leases WHERE active = 1)," & _
        " (SELECT COALESCE(SUM(amount), 0) FROM rent_charges) -" & _
        " (SELECT COALESCE(SUM(amount), 0) FROM rent_payments)," & _
        " (SELECT COUNT(*) FROM maintenance_tickets WHERE status <> 'done')," & _
        " (SELECT COALESCE(SUM(amount), 0) FROM rent_payments)"
End Function

Public Function RecentColumnCount() As Long
    RecentColumnCount = 6
End Function

Public Function RecentSql() As String
    RecentSql = _
        "SELECT rp.receipt_no, substr(rp.at, 1, 16), t.name, rp.amount," & _
        "       rp.method, rp.operator" & _
        "  FROM rent_payments rp" & _
        "  JOIN leases l ON l.id = rp.lease_id" & _
        "  JOIN tenants t ON t.id = l.tenant_id" & _
        " ORDER BY rp.id DESC LIMIT 14"
End Function

' --------------------------------------------------------------- the desk

Public Function HasDesk() As Boolean
    HasDesk = True
End Function

Public Function DeskSheet() As String
    DeskSheet = "Rent"
End Function

Public Function DeskRefLabel() As String
    DeskRefLabel = "Lease no"
End Function

Public Function DeskColumnCount() As Long
    DeskColumnCount = 7
End Function

Public Function DeskRowsSql() As String
    DeskRowsSql = _
        "SELECT l.id, p.name, u.label, t.name," & _
        " (SELECT COALESCE(SUM(c.amount), 0) FROM rent_charges c" & _
        "    WHERE c.lease_id = l.id)," & _
        " (SELECT COALESCE(SUM(rp.amount), 0) FROM rent_payments rp" & _
        "    WHERE rp.lease_id = l.id)," & _
        " (SELECT COALESCE(SUM(c.amount), 0) FROM rent_charges c" & _
        "    WHERE c.lease_id = l.id) -" & _
        " (SELECT COALESCE(SUM(rp.amount), 0) FROM rent_payments rp" & _
        "    WHERE rp.lease_id = l.id)" & _
        " FROM leases l" & _
        " JOIN units u ON u.id = l.unit_id" & _
        " JOIN properties p ON p.id = u.property_id" & _
        " JOIN tenants t ON t.id = l.tenant_id" & _
        " WHERE l.active = 1 AND (? = '' OR p.name = ?)" & _
        " ORDER BY p.name, u.label"
End Function

Public Function DeskRowsParams(ByVal scope As String) As Variant
    DeskRowsParams = Array(scope, scope)
End Function

''' Resolves the typed lease number to its id and a name to put on the
''' receipt line. Two columns, because mod_App reads both.
Public Function DeskLookupSql() As String
    DeskLookupSql = _
        "SELECT l.id, t.name || ' — ' || u.label" & _
        "  FROM leases l" & _
        "  JOIN units u ON u.id = l.unit_id" & _
        "  JOIN tenants t ON t.id = l.tenant_id" & _
        " WHERE l.id = ? AND l.active = 1"
End Function

Public Function PaymentInsertSql() As String
    PaymentInsertSql = _
        "INSERT INTO rent_payments (lease_id, receipt_no, amount, method," & _
        " operator, at) VALUES (?, ?, ?, ?, ?, ?)"
End Function

Public Function PaymentInsertParams(ByVal leaseId As Long, ByVal receipt As String, _
                                    ByVal amount As Double, ByVal method As String, _
                                    ByVal operator As String) As Variant
    PaymentInsertParams = Array(leaseId, receipt, amount, method, operator, _
                                mod_App.IsoNow())
End Function

Public Function ReceiptCountSql() As String
    ReceiptCountSql = _
        "SELECT COUNT(*) AS n FROM rent_payments WHERE receipt_no LIKE ?"
End Function

Public Function DeskSelectorSql() As String
    DeskSelectorSql = "SELECT name FROM properties ORDER BY name"
End Function

' -------------------------------------------------------------- the grids

Public Function GridCount() As Long
    GridCount = 4
End Function

Public Function GridSheet(ByVal i As Long) As String
    Select Case i
        Case 1: GridSheet = "Units"
        Case 2: GridSheet = "Tenants"
        Case 3: GridSheet = "Leases"
        Case 4: GridSheet = "Maintenance"
    End Select
End Function

Public Function GridColumns(ByVal i As Long) As Long
    Select Case i
        Case 1: GridColumns = 4
        Case 2: GridColumns = 3
        Case 3: GridColumns = 8
        Case 4: GridColumns = 9
    End Select
End Function

''' Columns that must carry something before a row is written. Column 1 is
''' the id and is never one of them: a blank id is what makes a row new.
Public Function GridRequired(ByVal i As Long) As Variant
    Select Case i
        Case 1: GridRequired = Array(2, 3)
        Case 2: GridRequired = Array(2)
        Case 3: GridRequired = Array(3, 4)
        Case 4: GridRequired = Array(3, 4)
    End Select
End Function

Public Function GridSelect(ByVal i As Long) As String
    Select Case i
        Case 1: GridSelect = UnitsSql()
        Case 2: GridSelect = TenantsSql()
        Case 3: GridSelect = LeasesSql()
        Case 4: GridSelect = TicketsSql()
    End Select
End Function

Public Function GridSelectParams(ByVal i As Long) As Variant
    GridSelectParams = Array()
End Function

Public Function GridInsert(ByVal i As Long) As String
    Select Case i
        Case 1: GridInsert = UnitAddSql()
        Case 2: GridInsert = TenantAddSql()
        Case 3: GridInsert = LeaseAddSql()
        Case 4: GridInsert = TicketAddSql()
    End Select
End Function

Public Function GridInsertParams(ByVal i As Long, ByVal ws As Worksheet, _
                                 ByVal r As Long) As Variant
    Select Case i
        Case 1: GridInsertParams = UnitAddParams(ws, r)
        Case 2: GridInsertParams = TenantAddParams(ws, r)
        Case 3: GridInsertParams = LeaseAddParams(ws, r)
        Case 4: GridInsertParams = TicketAddParams(ws, r)
    End Select
End Function

Public Function GridUpdate(ByVal i As Long) As String
    Select Case i
        Case 1: GridUpdate = UnitSaveSql()
        Case 2: GridUpdate = TenantSaveSql()
        Case 3: GridUpdate = LeaseSaveSql()
        Case 4: GridUpdate = TicketSaveSql()
    End Select
End Function

Public Function GridUpdateParams(ByVal i As Long, ByVal ws As Worksheet, _
                                 ByVal r As Long) As Variant
    Select Case i
        Case 1: GridUpdateParams = UnitSaveParams(ws, r)
        Case 2: GridUpdateParams = TenantSaveParams(ws, r)
        Case 3: GridUpdateParams = LeaseSaveParams(ws, r)
        Case 4: GridUpdateParams = TicketSaveParams(ws, r)
    End Select
End Function

''' Dropdowns on the columns where a typo would silently create nothing.
Public Sub FillGridSelectors(ByVal i As Long)
    ' Nothing on these four: the lookup columns are resolved by name at save
    ' time and a name that matches nothing is bound as NULL rather than
    ' guessed at, which the NOT NULL constraint then refuses outright.
End Sub

' ------------------------------------------------------------------ units

Public Function UnitsSql() As String
    UnitsSql = _
        "SELECT u.id, p.name, u.label, u.rent" & _
        "  FROM units u JOIN properties p ON p.id = u.property_id" & _
        " ORDER BY p.name, u.label"
End Function

Public Function UnitAddSql() As String
    UnitAddSql = "INSERT INTO units (property_id, label, rent) VALUES (?, ?, ?)"
End Function

Public Function UnitAddParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    UnitAddParams = Array( _
        PropertyId(CStr(ws.Cells(r, 2).Value)), _
        Trim$(CStr(ws.Cells(r, 3).Value)), _
        mod_App.Num(ws.Cells(r, 4).Value))
End Function

Public Function UnitSaveSql() As String
    UnitSaveSql = _
        "UPDATE units SET property_id = ?, label = ?, rent = ? WHERE id = ?"
End Function

Public Function UnitSaveParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    UnitSaveParams = Array( _
        PropertyId(CStr(ws.Cells(r, 2).Value)), _
        Trim$(CStr(ws.Cells(r, 3).Value)), _
        mod_App.Num(ws.Cells(r, 4).Value), _
        CLng(mod_App.Num(ws.Cells(r, 1).Value)))
End Function

' ---------------------------------------------------------------- tenants

Public Function TenantsSql() As String
    TenantsSql = "SELECT id, name, phone FROM tenants ORDER BY name"
End Function

Public Function TenantAddSql() As String
    TenantAddSql = _
        "INSERT INTO tenants (name, phone, created_at) VALUES (?, ?, ?)"
End Function

Public Function TenantAddParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    TenantAddParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        Trim$(CStr(ws.Cells(r, 3).Value)), _
        mod_App.IsoNow())
End Function

Public Function TenantSaveSql() As String
    TenantSaveSql = "UPDATE tenants SET name = ?, phone = ? WHERE id = ?"
End Function

Public Function TenantSaveParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    TenantSaveParams = Array( _
        Trim$(CStr(ws.Cells(r, 2).Value)), _
        Trim$(CStr(ws.Cells(r, 3).Value)), _
        CLng(mod_App.Num(ws.Cells(r, 1).Value)))
End Function

' ----------------------------------------------------------------- leases

Public Function LeasesSql() As String
    LeasesSql = _
        "SELECT l.id, p.name, u.label, t.name, l.rent, l.started_on," & _
        "       COALESCE(l.ended_on, ''), l.active" & _
        "  FROM leases l" & _
        "  JOIN units u ON u.id = l.unit_id" & _
        "  JOIN properties p ON p.id = u.property_id" & _
        "  JOIN tenants t ON t.id = l.tenant_id" & _
        " ORDER BY p.name, u.label"
End Function

Public Function LeaseAddSql() As String
    LeaseAddSql = _
        "INSERT INTO leases (unit_id, tenant_id, rent, started_on, ended_on," & _
        " active) VALUES (?, ?, ?, ?, ?, ?)"
End Function

Public Function LeaseAddParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    LeaseAddParams = Array( _
        UnitId(CStr(ws.Cells(r, 2).Value), CStr(ws.Cells(r, 3).Value)), _
        TenantId(CStr(ws.Cells(r, 4).Value)), _
        mod_App.Num(ws.Cells(r, 5).Value), _
        mod_App.IsoDate(ws.Cells(r, 6).Value), _
        EndedOn(ws.Cells(r, 7).Value), _
        ActiveFlag(ws.Cells(r, 8).Value))
End Function

Public Function LeaseSaveSql() As String
    LeaseSaveSql = _
        "UPDATE leases SET unit_id = ?, tenant_id = ?, rent = ?," & _
        " started_on = ?, ended_on = ?, active = ? WHERE id = ?"
End Function

Public Function LeaseSaveParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    LeaseSaveParams = Array( _
        UnitId(CStr(ws.Cells(r, 2).Value), CStr(ws.Cells(r, 3).Value)), _
        TenantId(CStr(ws.Cells(r, 4).Value)), _
        mod_App.Num(ws.Cells(r, 5).Value), _
        mod_App.IsoDate(ws.Cells(r, 6).Value), _
        EndedOn(ws.Cells(r, 7).Value), _
        ActiveFlag(ws.Cells(r, 8).Value), _
        CLng(mod_App.Num(ws.Cells(r, 1).Value)))
End Function

''' NULL rather than "" for an open-ended lease: `ended_on` is nullable on
''' purpose, and an empty string there would make a lease look ended on a
''' date nobody can read.
Private Function EndedOn(ByVal v As Variant) As Variant
    If mod_App.IsBlank(v) Then
        EndedOn = Empty
    Else
        EndedOn = mod_App.IsoDate(v)
    End If
End Function

Private Function ActiveFlag(ByVal v As Variant) As Long
    If mod_App.IsBlank(v) Then ActiveFlag = 1: Exit Function
    Select Case LCase$(Trim$(CStr(v)))
        Case "0", "no", "n", "false", "ended": ActiveFlag = 0
        Case Else: ActiveFlag = 1
    End Select
End Function

' ------------------------------------------------------------ maintenance

Public Function TicketsSql() As String
    TicketsSql = _
        "SELECT m.id, p.name, u.label, m.summary, m.priority, m.status," & _
        "       m.cost, m.raised_at, COALESCE(m.closed_at, '')" & _
        "  FROM maintenance_tickets m" & _
        "  JOIN units u ON u.id = m.unit_id" & _
        "  JOIN properties p ON p.id = u.property_id" & _
        " ORDER BY m.status, m.raised_at DESC"
End Function

Public Function TicketAddSql() As String
    TicketAddSql = _
        "INSERT INTO maintenance_tickets (unit_id, summary, priority, status," & _
        " cost, raised_at, closed_at) VALUES (?, ?, ?, ?, ?, ?, ?)"
End Function

Public Function TicketAddParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    TicketAddParams = Array( _
        UnitId(CStr(ws.Cells(r, 2).Value), CStr(ws.Cells(r, 3).Value)), _
        Trim$(CStr(ws.Cells(r, 4).Value)), _
        Priority(ws.Cells(r, 5).Value), _
        Status(ws.Cells(r, 6).Value), _
        mod_App.Num(ws.Cells(r, 7).Value), _
        mod_App.IsoNow(), _
        ClosedAt(ws.Cells(r, 9).Value))
End Function

Public Function TicketSaveSql() As String
    TicketSaveSql = _
        "UPDATE maintenance_tickets SET unit_id = ?, summary = ?," & _
        " priority = ?, status = ?, cost = ?, closed_at = ? WHERE id = ?"
End Function

Public Function TicketSaveParams(ByVal ws As Worksheet, ByVal r As Long) As Variant
    TicketSaveParams = Array( _
        UnitId(CStr(ws.Cells(r, 2).Value), CStr(ws.Cells(r, 3).Value)), _
        Trim$(CStr(ws.Cells(r, 4).Value)), _
        Priority(ws.Cells(r, 5).Value), _
        Status(ws.Cells(r, 6).Value), _
        mod_App.Num(ws.Cells(r, 7).Value), _
        ClosedAt(ws.Cells(r, 9).Value), _
        CLng(mod_App.Num(ws.Cells(r, 1).Value)))
End Function

''' The three the CHECK constraint allows. Anything else is normal rather
''' than a refused write, because a ticket with a mistyped priority is still
''' a ticket somebody raised.
Private Function Priority(ByVal v As Variant) As String
    Select Case LCase$(Trim$(CStr(v)))
        Case "low": Priority = "low"
        Case "urgent": Priority = "urgent"
        Case Else: Priority = "normal"
    End Select
End Function

Private Function Status(ByVal v As Variant) As String
    Select Case LCase$(Replace$(Trim$(CStr(v)), " ", "_"))
        Case "in_progress": Status = "in_progress"
        Case "done", "closed": Status = "done"
        Case Else: Status = "open"
    End Select
End Function

Private Function ClosedAt(ByVal v As Variant) As Variant
    If mod_App.IsBlank(v) Then
        ClosedAt = Empty
    Else
        ClosedAt = Trim$(CStr(v))
    End If
End Function

' ---------------------------------------------------------------- lookups

Public Function PropertyId(ByVal name As String) As Variant
    PropertyId = mod_App.LookupId("SELECT id FROM properties WHERE name = ?", name)
End Function

Public Function TenantId(ByVal name As String) As Variant
    TenantId = mod_App.LookupId("SELECT id FROM tenants WHERE name = ?", name)
End Function

''' A unit is unique per property, not globally, so this cannot go through
''' LookupId — which binds exactly one value on purpose.
Public Function UnitId(ByVal propertyName As String, ByVal label As String) As Variant
    If Trim$(propertyName) = "" Or Trim$(label) = "" Then UnitId = Empty: Exit Function
    Dim cols() As String, rows As Variant
    rows = mod_SQLite.SQL_Query( _
        "SELECT u.id FROM units u JOIN properties p ON p.id = u.property_id" & _
        " WHERE p.name = ? AND u.label = ?", cols, _
        Array(Trim$(propertyName), Trim$(label)))
    If UBound(rows, 1) < LBound(rows, 1) Then
        UnitId = Empty
    Else
        UnitId = CLng(mod_App.Num(rows(1, 1)))
    End If
End Function

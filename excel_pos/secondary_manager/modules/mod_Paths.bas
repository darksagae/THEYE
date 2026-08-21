Attribute VB_Name = "mod_Paths"
Option Explicit

' ============================================================================
' Finding the app's own files.
'
' Much simpler than the car_sales companion's equivalent, and deliberately so.
' That one has to search, because Flutter's path_provider buries the database
' under an app-support folder whose name depends on the built exe. These
' products use TheyeStorage, which puts everything at a **fixed, visible**
' path on purpose:
'
'     %PUBLIC%\Theye\<Product>\data\<db>       the database
'     %PUBLIC%\Theye\<Product>\company\        logo and company_profile.json
'     %PUBLIC%\Theye\<Product>\reports\        what the app prints
'
' The reason given in theye_storage.dart is worth repeating: a head teacher
' who wants to back up or hand over their own data should be able to find it
' without being talked through a hidden path. That decision is what lets this
' module be twenty lines of string building instead of a recursive search.
'
' A search fallback is kept anyway, for the case where somebody has moved the
' folder, and the Settings sheet can override both.
'
' UNTESTED: written from documented VBA/WinAPI patterns, with no Excel in the
' environment that wrote it. Expect to debug real errors on first run.
' ============================================================================

Private Const SH_SET As String = "Settings"

''' The visible root the app writes under: %PUBLIC%\Theye on Windows.
Public Function TheyeRoot() As String
    Dim base As String
    base = Environ$("PUBLIC")
    If base = "" Then base = Environ$("USERPROFILE")
    If base = "" Then Exit Function
    TheyeRoot = base & "\Theye"
End Function

Public Function ProductRoot(ByVal productFolder As String) As String
    Dim r As String
    r = TheyeRoot()
    If r = "" Then Exit Function
    ProductRoot = r & "\" & productFolder
End Function

''' Full path to the database, honouring the Settings override first.
Public Function DatabasePath(ByVal productFolder As String, _
                             ByVal dbFile As String) As String
    Dim ovr As String
    On Error Resume Next
    ovr = Trim$(CStr(ThisWorkbook.Worksheets(SH_SET).Range("B4").Value))
    On Error GoTo 0
    If ovr <> "" Then
        If Dir(ovr) <> "" Then DatabasePath = ovr: Exit Function
    End If

    Dim direct As String
    direct = ProductRoot(productFolder) & "\data\" & dbFile
    If Dir(direct) <> "" Then DatabasePath = direct: Exit Function

    ' Somebody moved it. Look under the Theye root, then the profile.
    Dim hit As String
    hit = FindUnder(TheyeRoot(), dbFile, 3)
    If hit = "" Then hit = FindUnder(Environ$("USERPROFILE"), dbFile, 3)
    DatabasePath = hit
End Function

''' The company profile the setup wizard wrote. Used for the workbook's
''' letterhead, so an unbranded workbook is a missing file rather than a
''' hardcoded name.
Public Function ProfilePath(ByVal productFolder As String) As String
    Dim direct As String
    direct = ProductRoot(productFolder) & "\company\company_profile.json"
    If Dir(direct) <> "" Then ProfilePath = direct: Exit Function
    ProfilePath = FindUnder(TheyeRoot(), "company_profile.json", 3)
End Function

''' Depth-limited search. Only a fallback -- the direct path above is the
''' normal case.
Public Function FindUnder(ByVal root As String, ByVal fileName As String, _
                          ByVal depth As Long) As String
    If root = "" Or depth < 0 Then Exit Function
    Dim fso As Object
    Set fso = CreateObject("Scripting.FileSystemObject")
    If Not fso.FolderExists(root) Then Exit Function

    Dim direct As String
    direct = fso.BuildPath(root, fileName)
    If fso.FileExists(direct) Then FindUnder = direct: Exit Function
    If depth = 0 Then Exit Function

    On Error Resume Next
    Dim sub_ As Object, hit As String
    For Each sub_ In fso.GetFolder(root).SubFolders
        hit = FindUnder(sub_.Path, fileName, depth - 1)
        If hit <> "" Then FindUnder = hit: Exit Function
    Next sub_
    On Error GoTo 0
End Function

''' Pulls one string value out of the profile JSON without a JSON parser.
''' Crude on purpose: the file is written by our own code with a known shape,
''' and a parser is a lot of VBA to carry for three fields.
Public Function ProfileValue(ByVal jsonPath As String, ByVal key As String) As String
    If jsonPath = "" Then Exit Function
    If Dir(jsonPath) = "" Then Exit Function

    Dim fso As Object, ts As Object, body As String
    Set fso = CreateObject("Scripting.FileSystemObject")
    On Error Resume Next
    Set ts = fso.OpenTextFile(jsonPath, 1, False, -1)   ' -1 = TristateTrue, UTF-16
    If ts Is Nothing Then Set ts = fso.OpenTextFile(jsonPath, 1)
    body = ts.ReadAll
    ts.Close
    On Error GoTo 0
    If body = "" Then Exit Function

    Dim needle As String, i As Long, j As Long
    needle = """" & key & """"
    i = InStr(1, body, needle, vbTextCompare)
    If i = 0 Then Exit Function
    i = InStr(i + Len(needle), body, ":")
    If i = 0 Then Exit Function
    i = InStr(i, body, """")
    If i = 0 Then Exit Function
    j = InStr(i + 1, body, """")
    If j = 0 Then Exit Function
    ProfileValue = Mid$(body, i + 1, j - i - 1)
End Function

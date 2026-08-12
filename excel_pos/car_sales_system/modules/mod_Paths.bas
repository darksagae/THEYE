Attribute VB_Name = "mod_Paths"
Option Explicit

' ============================================================================
' Finds the three files this workbook reads from the desktop app:
'
'   sales_system.db          the database (DatabaseHelper._initDatabase puts
'                            it in %LOCALAPPDATA%\THEYE_Car_Sales_System)
'   company_profile.json     branding, bank details (CompanyConfig)
'   shared_preferences.json  usernames + password hashes (AuthService)
'
' The last two live under Flutter's "application support" directory, whose
' exact name depends on the built exe's version metadata -- so rather than
' guess, we search the usual roots a couple of levels deep. Anything not
' found automatically can be typed onto the Settings sheet.
' ============================================================================

Private Const SHEET_SETTINGS As String = "Settings"

Private mDbPath As String
Private mProfilePath As String
Private mPrefsPath As String

Private Function SettingsOverride(ByVal cell As String) As String
    On Error Resume Next
    SettingsOverride = Trim$(ThisWorkbook.Worksheets(SHEET_SETTINGS).Range(cell).Value)
    On Error GoTo 0
End Function

''' Depth-limited search for [fileName] beneath [root]. Flutter's support
''' dir is at most a couple of levels down (%APPDATA%\<company>\<product>),
''' so depth 3 is plenty and keeps this fast.
Private Function FindUnder(ByVal root As String, ByVal fileName As String, _
                           ByVal depth As Long) As String
    If root = "" Or depth < 0 Then Exit Function

    Dim fso As Object
    Set fso = CreateObject("Scripting.FileSystemObject")
    If Not fso.FolderExists(root) Then Exit Function

    On Error Resume Next
    Dim folder As Object
    Set folder = fso.GetFolder(root)
    If folder Is Nothing Then Exit Function

    Dim direct As String
    direct = fso.BuildPath(root, fileName)
    If fso.FileExists(direct) Then
        FindUnder = direct
        Exit Function
    End If

    If depth = 0 Then Exit Function

    Dim sub_ As Object, hit As String
    For Each sub_ In folder.SubFolders
        hit = FindUnder(sub_.Path, fileName, depth - 1)
        If hit <> "" Then
            FindUnder = hit
            Exit Function
        End If
    Next sub_
    On Error GoTo 0
End Function

Public Function DatabasePath() As String
    If mDbPath <> "" Then
        DatabasePath = mDbPath
        Exit Function
    End If

    Dim override As String
    override = SettingsOverride("B4")
    If override <> "" And Dir(override) <> "" Then
        mDbPath = override
        DatabasePath = mDbPath
        Exit Function
    End If

    ' The app hardcodes this location on Windows.
    Dim expected As String
    expected = Environ$("LOCALAPPDATA") & "\THEYE_Car_Sales_System\sales_system.db"
    If Dir(expected) <> "" Then
        mDbPath = expected
    Else
        mDbPath = FindUnder(Environ$("LOCALAPPDATA"), "sales_system.db", 2)
        If mDbPath = "" Then mDbPath = FindUnder(Environ$("APPDATA"), "sales_system.db", 2)
        If mDbPath = "" Then mDbPath = FindUnder(Environ$("USERPROFILE"), "sales_system.db", 1)
    End If
    DatabasePath = mDbPath
End Function

Public Function ProfilePath() As String
    If mProfilePath <> "" Then
        ProfilePath = mProfilePath
        Exit Function
    End If
    Dim override As String
    override = SettingsOverride("B5")
    If override <> "" And Dir(override) <> "" Then
        mProfilePath = override
    Else
        mProfilePath = FindUnder(Environ$("APPDATA"), "company_profile.json", 3)
        If mProfilePath = "" Then _
            mProfilePath = FindUnder(Environ$("LOCALAPPDATA"), "company_profile.json", 3)
    End If
    ProfilePath = mProfilePath
End Function

Public Function PrefsPath() As String
    If mPrefsPath <> "" Then
        PrefsPath = mPrefsPath
        Exit Function
    End If
    Dim override As String
    override = SettingsOverride("B6")
    If override <> "" And Dir(override) <> "" Then
        mPrefsPath = override
    Else
        mPrefsPath = FindUnder(Environ$("APPDATA"), "shared_preferences.json", 3)
        If mPrefsPath = "" Then _
            mPrefsPath = FindUnder(Environ$("LOCALAPPDATA"), "shared_preferences.json", 3)
    End If
    PrefsPath = mPrefsPath
End Function

''' Whole-file read, used for the two JSON files.
Public Function ReadAllText(ByVal path As String) As String
    If path = "" Then Exit Function
    If Dir(path) = "" Then Exit Function
    Dim stream As Object
    Set stream = CreateObject("ADODB.Stream")
    stream.Type = 2
    stream.Charset = "utf-8"
    stream.Open
    stream.LoadFromFile path
    ReadAllText = stream.ReadText
    stream.Close
End Function

''' Writes the resolved locations onto the Settings sheet so it's obvious
''' what the workbook actually latched onto.
Public Sub ShowResolvedPaths()
    On Error Resume Next
    With ThisWorkbook.Worksheets(SHEET_SETTINGS)
        .Range("B9").Value = IIf(DatabasePath() = "", "-- not found --", DatabasePath())
        .Range("B10").Value = IIf(ProfilePath() = "", "-- not found --", ProfilePath())
        .Range("B11").Value = IIf(PrefsPath() = "", "-- not found --", PrefsPath())
    End With
    On Error GoTo 0
End Sub

''' Clears cached lookups so edited Settings overrides take effect.
Public Sub ResetPathCache()
    mDbPath = ""
    mProfilePath = ""
    mPrefsPath = ""
End Sub

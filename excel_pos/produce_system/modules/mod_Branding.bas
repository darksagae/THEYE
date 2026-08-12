Attribute VB_Name = "mod_Branding"
Option Explicit

' ============================================================================
' Brand colors (from produce_system/lib/theme/glass_liquid_theme.dart) and
' the company profile reader. The profile is the SAME file the Flutter
' app's setup wizard writes (company/produce_profile.json next to the
' database), so a rebrand done in the app shows up here automatically.
' ============================================================================

' VBA's .Color property is BGR (reverse of the RGB hex you're used to
' reading from Flutter's 0xFFrrggbb), so these are exposed as functions
' built with RGB(r, g, b) rather than hardcoded Long literals -- that way
' the byte order is always correct regardless of platform.
Public Function BrandBlue() As Long
    BrandBlue = RGB(&H3B, &H82, &HF6)   ' #3B82F6
End Function
Public Function BrandGreen() As Long
    BrandGreen = RGB(&H10, &HB9, &H81)  ' #10B981
End Function
Public Function BrandOrange() As Long
    BrandOrange = RGB(&HF5, &H9E, &HB)  ' #F59E0B
End Function
Public Function BrandRed() As Long
    BrandRed = RGB(&HEF, &H44, &H44)    ' #EF4444
End Function
Public Function BrandDarkBg() As Long
    BrandDarkBg = RGB(&HA, &HA, &HA)    ' #0A0A0A
End Function

Public CompanyName As String
Public Currency As String
Public LogoPath As String
Public BagThresholdKg As Double
Public PayBelowThreshold As Double
Public PayAtOrAboveThreshold As Double

' Very small, purpose-built reader for produce_profile.json's flat
' key/value shape -- not a general JSON parser. Good enough because we
' control the exact shape of this file (see produce_config.dart's toJson).
Private Function JsonStringField(ByVal json As String, ByVal key As String) As String
    Dim pattern As String, p As Long, startQ As Long, endQ As Long
    pattern = """" & key & """"
    p = InStr(json, pattern)
    If p = 0 Then Exit Function
    p = InStr(p, json, ":")
    If p = 0 Then Exit Function
    startQ = InStr(p, json, """")
    If startQ = 0 Then Exit Function
    endQ = InStr(startQ + 1, json, """")
    Do While endQ > 0 And Mid$(json, endQ - 1, 1) = "\"
        endQ = InStr(endQ + 1, json, """")
    Loop
    If endQ = 0 Then Exit Function
    JsonStringField = Mid$(json, startQ + 1, endQ - startQ - 1)
End Function

Private Function JsonNumberField(ByVal json As String, ByVal key As String, ByVal default As Double) As Double
    Dim pattern As String, p As Long, i As Long, ch As String, numStr As String
    pattern = """" & key & """"
    p = InStr(json, pattern)
    If p = 0 Then
        JsonNumberField = default
        Exit Function
    End If
    p = InStr(p, json, ":")
    If p = 0 Then
        JsonNumberField = default
        Exit Function
    End If
    i = p + 1
    Do While i <= Len(json) And Mid$(json, i, 1) = " "
        i = i + 1
    Loop
    numStr = ""
    Do While i <= Len(json)
        ch = Mid$(json, i, 1)
        If (ch >= "0" And ch <= "9") Or ch = "." Or ch = "-" Then
            numStr = numStr & ch
            i = i + 1
        Else
            Exit Do
        End If
    Loop
    If numStr = "" Then
        JsonNumberField = default
    Else
        JsonNumberField = CDbl(numStr)
    End If
End Function

''' Reads company/produce_profile.json from the same folder the database
''' lives in (see mod_App.FindDatabasePath) and populates the module-level
''' branding variables above. Call once after FindDatabasePath succeeds.
Public Function LoadBranding(ByVal dbFolder As String) As Boolean
    Dim profilePath As String
    profilePath = dbFolder & "\company\produce_profile.json"
    If Dir(profilePath) = "" Then
        LoadBranding = False
        Exit Function
    End If

    Dim ff As Integer, json As String, line As String
    ff = FreeFile
    Open profilePath For Input As #ff
    Do While Not EOF(ff)
        Line Input #ff, line
        json = json & line & vbCrLf
    Loop
    Close #ff

    CompanyName = JsonStringField(json, "companyName")
    Currency = JsonStringField(json, "currency")
    If Currency = "" Then Currency = "UGX"
    LogoPath = JsonStringField(json, "logoPath")
    BagThresholdKg = JsonNumberField(json, "bagThresholdKg", 150)
    PayBelowThreshold = JsonNumberField(json, "payBelowThreshold", 1000)
    PayAtOrAboveThreshold = JsonNumberField(json, "payAtOrAboveThreshold", 1500)
    LoadBranding = True
End Function

''' Inserts the company logo into a worksheet at the given cell, replacing
''' any picture already placed there by a previous call (so re-running
''' RefreshDashboard doesn't stack duplicate images).
Public Sub PlaceLogo(ByVal ws As Worksheet, ByVal topLeftCell As String)
    Dim shp As Shape
    For Each shp In ws.Shapes
        If shp.Name = "CompanyLogo" Then
            shp.Delete
            Exit For
        End If
    Next shp

    If LogoPath = "" Or Dir(LogoPath) = "" Then Exit Sub
    Dim rng As Range
    Set rng = ws.Range(topLeftCell)
    Dim pic As Shape
    Set pic = ws.Shapes.AddPicture(LogoPath, msoFalse, msoCTrue, rng.Left, rng.Top, 40, 40)
    pic.Name = "CompanyLogo"
End Sub

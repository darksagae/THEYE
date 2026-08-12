Attribute VB_Name = "mod_Crypto"
Option Explicit

' ============================================================================
' SHA-256, matching AuthService._hash() in the desktop app
' (sha256.convert(utf8.encode(password)) rendered as lowercase hex).
'
' Uses bcrypt.dll, which ships with Windows -- BCryptHash is the one-shot
' hashing call available since Windows 8, so there's nothing to install
' and no hand-rolled crypto to get wrong.
' ============================================================================

Private Const STATUS_SUCCESS As Long = 0
Private Const SHA256_LEN As Long = 32

#If VBA7 Then
    Private Declare PtrSafe Function BCryptOpenAlgorithmProvider Lib "bcrypt.dll" ( _
        ByRef phAlgorithm As LongPtr, ByVal pszAlgId As LongPtr, _
        ByVal pszImplementation As LongPtr, ByVal dwFlags As Long) As Long
    Private Declare PtrSafe Function BCryptCloseAlgorithmProvider Lib "bcrypt.dll" ( _
        ByVal hAlgorithm As LongPtr, ByVal dwFlags As Long) As Long
    Private Declare PtrSafe Function BCryptHash Lib "bcrypt.dll" ( _
        ByVal hAlgorithm As LongPtr, ByVal pbSecret As LongPtr, ByVal cbSecret As Long, _
        ByRef pbInput As Any, ByVal cbInput As Long, _
        ByRef pbOutput As Any, ByVal cbOutput As Long) As Long
#Else
    Private Declare Function BCryptOpenAlgorithmProvider Lib "bcrypt.dll" ( _
        ByRef phAlgorithm As Long, ByVal pszAlgId As Long, _
        ByVal pszImplementation As Long, ByVal dwFlags As Long) As Long
    Private Declare Function BCryptCloseAlgorithmProvider Lib "bcrypt.dll" ( _
        ByVal hAlgorithm As Long, ByVal dwFlags As Long) As Long
    Private Declare Function BCryptHash Lib "bcrypt.dll" ( _
        ByVal hAlgorithm As Long, ByVal pbSecret As Long, ByVal cbSecret As Long, _
        ByRef pbInput As Any, ByVal cbInput As Long, _
        ByRef pbOutput As Any, ByVal cbOutput As Long) As Long
#End If

''' UTF-8 bytes of a VBA string -- the app hashes utf8.encode(password),
''' so anything non-ASCII must be encoded the same way to match.
Private Function Utf8Bytes(ByVal text As String) As Byte()
    Dim stream As Object
    Set stream = CreateObject("ADODB.Stream")
    stream.Type = 2                 ' text
    stream.Charset = "utf-8"
    stream.Open
    stream.WriteText text
    stream.Position = 0
    stream.Type = 1                 ' binary
    stream.Position = 3             ' skip the UTF-8 BOM ADODB prepends
    Utf8Bytes = stream.Read
    stream.Close
End Function

''' Lowercase hex SHA-256 of [text]. Returns "" if the hash call fails.
Public Function Sha256Hex(ByVal text As String) As String
    Dim algId As String
    algId = "SHA256" & vbNullChar

    Dim hAlg As LongPtr
    If BCryptOpenAlgorithmProvider(hAlg, StrPtr(algId), 0, 0) <> STATUS_SUCCESS Then
        Sha256Hex = ""
        Exit Function
    End If

    Dim data() As Byte
    data = Utf8Bytes(text)

    Dim digest(0 To SHA256_LEN - 1) As Byte
    Dim rc As Long
    If UBound(data) < LBound(data) Then
        ' Empty input still has a defined SHA-256; pass a zero-length buffer.
        Dim emptyBuf(0 To 0) As Byte
        rc = BCryptHash(hAlg, 0, 0, emptyBuf(0), 0, digest(0), SHA256_LEN)
    Else
        rc = BCryptHash(hAlg, 0, 0, data(0), UBound(data) - LBound(data) + 1, _
                        digest(0), SHA256_LEN)
    End If
    BCryptCloseAlgorithmProvider hAlg, 0

    If rc <> STATUS_SUCCESS Then
        Sha256Hex = ""
        Exit Function
    End If

    Dim out As String, i As Long
    out = String$(SHA256_LEN * 2, "0")
    For i = 0 To SHA256_LEN - 1
        Mid$(out, i * 2 + 1, 2) = Right$("0" & LCase$(Hex$(digest(i))), 2)
    Next i
    Sha256Hex = out
End Function

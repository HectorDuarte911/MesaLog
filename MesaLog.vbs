' MesaLog launcher
' Double-click this file to start the local MesaLog server without any console
' window and open the game in the default browser.
'
' Optional arguments (handy for scripting and testing):
'   --no-browser    start the server but do not open a browser
'   --port <n>      use another port (default 8080)
'
' If SWI-Prolog is installed in a non-standard place, set MESALOG_SWIPL to the
' full path of swipl.exe before double-clicking, or add its bin directory to PATH.

Option Explicit

Const DEFAULT_PORT = 8080

Dim fso, shell, args, port, openBrowser, i
Set fso = CreateObject("Scripting.FileSystemObject")
Set shell = CreateObject("WScript.Shell")
Set args = WScript.Arguments

port = DEFAULT_PORT
openBrowser = True

For i = 0 To args.Count - 1
  Select Case LCase(args(i))
    Case "--no-browser"
      openBrowser = False
    Case "--port"
      If i + 1 < args.Count Then
        If IsNumeric(args(i + 1)) Then port = CLng(args(i + 1))
        i = i + 1
      End If
  End Select
Next

Dim baseDir, url, swipl
baseDir = fso.GetParentFolderName(WScript.ScriptFullName)
url = "http://localhost:" & port & "/"

If Not ServerUp(url) Then
  swipl = FindSwipl()
  If swipl = "" Then
    MsgBox "MesaLog could not find SWI-Prolog." & vbCrLf & vbCrLf & _
           "Install it from https://www.swi-prolog.org/Download.html, or set " & _
           "MESALOG_SWIPL to the full path of swipl.exe.", vbCritical, "MesaLog"
    WScript.Quit 1
  End If

  shell.CurrentDirectory = baseDir
  shell.Environment("PROCESS")("MESALOG_PORT") = CStr(port)

  On Error Resume Next
  ' 0 = hidden window, False = do not wait for the server to exit.
  shell.Run Quote(swipl) & " -q examples\web_ui.pl", 0, False
  If Err.Number <> 0 Then
    MsgBox "MesaLog could not start SWI-Prolog:" & vbCrLf & Err.Description, _
           vbCritical, "MesaLog"
    WScript.Quit 1
  End If
  On Error GoTo 0

  If Not WaitForServer(url, 25000) Then
    MsgBox "MesaLog is taking too long to start." & vbCrLf & vbCrLf & _
           "Check that port " & port & " is free and that SWI-Prolog works.", _
           vbExclamation, "MesaLog"
    WScript.Quit 1
  End If
End If

If openBrowser Then
  CreateObject("Shell.Application").ShellExecute url
End If

WScript.Quit 0

Function Quote(value)
  Quote = """" & value & """"
End Function

' True when the MesaLog API answers on url.
Function ServerUp(u)
  ServerUp = False
  On Error Resume Next
  Dim http
  Set http = CreateObject("MSXML2.ServerXMLHTTP.6.0")
  http.setTimeouts 400, 400, 400, 400
  http.open "GET", u & "api/games", False
  http.send
  If Err.Number = 0 Then
    If http.Status = 200 Then ServerUp = True
  End If
  Err.Clear
  On Error GoTo 0
End Function

Function WaitForServer(u, timeoutMs)
  Dim waited
  waited = 0
  Do While waited < timeoutMs
    If ServerUp(u) Then
      WaitForServer = True
      Exit Function
    End If
    WScript.Sleep 300
    waited = waited + 300
  Loop
  WaitForServer = False
End Function

' Finds swipl.exe without requiring a console: environment override, common
' install locations, then the bare name so Windows can resolve it via PATH.
Function FindSwipl()
  Dim override, candidates, candidate
  FindSwipl = ""

  override = shell.ExpandEnvironmentStrings("%MESALOG_SWIPL%")
  If override <> "" And override <> "%MESALOG_SWIPL%" Then
    If fso.FileExists(override) Then
      FindSwipl = override
      Exit Function
    End If
  End If

  candidates = Array( _
    shell.ExpandEnvironmentStrings("%ProgramFiles%\swipl\bin\swipl.exe"), _
    shell.ExpandEnvironmentStrings("%ProgramFiles(x86)%\swipl\bin\swipl.exe"), _
    shell.ExpandEnvironmentStrings("%ProgramW6432%\swipl\bin\swipl.exe"), _
    shell.ExpandEnvironmentStrings("%LOCALAPPDATA%\Programs\swipl\bin\swipl.exe"))

  For Each candidate In candidates
    If fso.FileExists(candidate) Then
      FindSwipl = candidate
      Exit Function
    End If
  Next

  FindSwipl = "swipl"
End Function

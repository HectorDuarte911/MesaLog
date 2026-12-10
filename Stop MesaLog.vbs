' Stop MesaLog
' Double-click this file to stop the hidden MesaLog server started by
' MesaLog.vbs. It only terminates swipl.exe processes running web_ui.pl.

Option Explicit

Dim wmi, procs, current, commandLine, stopped, quiet
stopped = 0
quiet = False

Dim i
For i = 0 To WScript.Arguments.Count - 1
  If LCase(WScript.Arguments(i)) = "--quiet" Then quiet = True
Next

Set wmi = GetObject("winmgmts:\\.\root\cimv2")
Set procs = wmi.ExecQuery("SELECT * FROM Win32_Process WHERE Name = 'swipl.exe'")

For Each current In procs
  commandLine = ""
  On Error Resume Next
  commandLine = current.CommandLine
  On Error GoTo 0

  If InStr(1, commandLine, "web_ui", vbTextCompare) > 0 Then
    On Error Resume Next
    current.Terminate
    If Err.Number = 0 Then stopped = stopped + 1
    Err.Clear
    On Error GoTo 0
  End If
Next

If Not quiet Then
  If stopped > 0 Then
    MsgBox "MesaLog stopped.", vbInformation, "MesaLog"
  Else
    MsgBox "MesaLog is not running.", vbInformation, "MesaLog"
  End If
End If

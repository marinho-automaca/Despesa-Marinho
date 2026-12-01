' Abre o Marinho - Gestao Contabil Inteligente (sem janela preta)
Set sh = CreateObject("WScript.Shell")
Set fs = CreateObject("Scripting.FileSystemObject")
pasta = fs.GetParentFolderName(WScript.ScriptFullName)
sh.Run "powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & pasta & "\servidor.ps1""", 0, False
WScript.Sleep 1200
url = "http://localhost:8787/"
edge1 = sh.ExpandEnvironmentStrings("%ProgramFiles(x86)%") & "\Microsoft\Edge\Application\msedge.exe"
edge2 = sh.ExpandEnvironmentStrings("%ProgramFiles%") & "\Microsoft\Edge\Application\msedge.exe"
chrome1 = sh.ExpandEnvironmentStrings("%ProgramFiles%") & "\Google\Chrome\Application\chrome.exe"
chrome2 = sh.ExpandEnvironmentStrings("%LocalAppData%") & "\Google\Chrome\Application\chrome.exe"
nav = ""
For Each c In Array(chrome1, chrome2, edge1, edge2)
  If nav = "" And fs.FileExists(c) Then nav = c
Next
If nav = "" Then
  sh.Run url
Else
  sh.Run """" & nav & """ --app=" & url & " --window-size=1400,900", 1, False
End If

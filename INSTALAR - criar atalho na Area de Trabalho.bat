@echo off
chcp 65001 >nul
set "PASTA=%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$s=New-Object -ComObject WScript.Shell; $l=$s.CreateShortcut([Environment]::GetFolderPath('Desktop')+'\Marinho Gestao Contabil.lnk'); $l.TargetPath='wscript.exe'; $l.Arguments='\"%PASTA%abrir.vbs\"'; $l.WorkingDirectory='%PASTA%'; $l.IconLocation='%PASTA%app\marinho.ico'; $l.Save()"
echo.
echo Atalho "Marinho Gestao Contabil" criado na Area de Trabalho.
echo Abra pelo atalho. Os dados ficam salvos neste computador (faca backup pelo app).
pause

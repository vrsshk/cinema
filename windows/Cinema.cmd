@echo off
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0Cinema.ps1" -Terminal
if errorlevel 1 pause

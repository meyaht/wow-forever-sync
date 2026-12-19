@echo off
REM Launches the WoW Sync window. Keep this file in the same folder as WoWSync.ps1.
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0WoWSync.ps1"

@echo off
rem ============================================================
rem  ValAim3D engine setup
rem  Downloads Godot 4.7 (standard, win64) from the official
rem  GitHub release, verifies its SHA-512 checksum, and unpacks
rem  it into .\engine\  -- about 80 MB download.
rem ============================================================
setlocal
set "DIR=%~dp0"
set "ZIP=%TEMP%\Godot_v4.7-stable_win64.exe.zip"
set "URL=https://github.com/godotengine/godot/releases/download/4.7-stable/Godot_v4.7-stable_win64.exe.zip"
set "SHA=41645a908eb3181d6f2d1201ed7b6d6f095f6a23aaed8903d5d255277cc8d142814f3e6817f865b3cac142c39b8aff99280091d3bbdaa301517730b3ba0522b9"

echo.
echo [1/3] Downloading Godot 4.7 (about 80 MB)...
curl.exe -L --fail -o "%ZIP%" "%URL%"
if errorlevel 1 goto :fail

echo [2/3] Verifying SHA-512 checksum...
set "GOT="
for /f %%H in ('powershell -NoProfile -Command "(Get-FileHash -Algorithm SHA512 -Path $env:TEMP\Godot_v4.7-stable_win64.exe.zip).Hash.ToLower()"') do set "GOT=%%H"
if /i not "%GOT%"=="%SHA%" (
    echo Checksum mismatch - the download is corrupted or tampered. Aborting.
    del "%ZIP%" >nul 2>&1
    goto :fail
)

echo [3/3] Unpacking into engine\ ...
powershell -NoProfile -Command "Expand-Archive -Force -Path $env:TEMP\Godot_v4.7-stable_win64.exe.zip -DestinationPath '%DIR%engine'"
if errorlevel 1 goto :fail
del "%ZIP%" >nul 2>&1

echo.
echo Done! Double-click the launcher .bat to play.
pause
exit /b 0

:fail
echo.
echo Setup failed. Check your internet connection and try again.
pause
exit /b 1

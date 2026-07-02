@echo off
rem AimTrainer3D launcher. Engine + game live entirely inside this folder.
rem The game writes NO data to the system (logging/caches disabled), but the
rem engine always creates an empty folder skeleton in AppData at startup.
rem Clean the skeleton from the previous run, then launch.
rd /s /q "%APPDATA%\Godot\app_userdata\AimTrainer3D" >nul 2>&1
rd "%APPDATA%\Godot\app_userdata" >nul 2>&1
rd "%APPDATA%\Godot" >nul 2>&1
start "" "%~dp0engine\Godot_v4.7-stable_win64.exe" --path "%~dp0game"

@echo off
rem Renders screenshots of the menus and HUD map into the shots folder (opens a game window briefly).
set "D=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe"
if exist "%D%\Godot_v4.7.2-stable_win64.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64.exe"
) else (
  set "G=%D%"
)
cd /d "%~dp0"
"%G%" --path . --resolution 1280x720 -s res://tools/penalty_shots.gd > penalty_shots_log.txt 2>&1

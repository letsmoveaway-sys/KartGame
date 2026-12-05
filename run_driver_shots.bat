@echo off
rem Renders close-ups of the driver (rest, steering, tuck, feet) and chase/onboard views into the shots folder.
set "D=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe"
if exist "%D%\Godot_v4.7.2-stable_win64.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64.exe"
) else (
  set "G=%D%"
)
cd /d "%~dp0"
"%G%" --path . --resolution 1280x720 -s res://tools/driver_shots.gd > shots_log.txt 2>&1

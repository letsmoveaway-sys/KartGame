@echo off
rem Compares game physics with the Club100 onboard video; writes line2_results.txt next to this file.
set "D=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe"
if exist "%D%\Godot_v4.7.2-stable_win64_console.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64_console.exe"
) else if exist "%D%\Godot_v4.7.2-stable_win64.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64.exe"
) else (
  set "G=%D%"
)
cd /d "%~dp0"
echo Using: %G% > line2_results.txt
"%G%" --headless --path . -s res://tools/line_drive_b.gd >> line2_results.txt 2>&1
echo Finished. Results are in line2_results.txt

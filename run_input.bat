@echo off
rem Runs the C1 input test (dead zone, steering curve, keyboard + pad combining) headless and writes input_results.txt next to this file.
rem Looks for Godot in Downloads (folder or file named Godot_v4.7.2-stable_win64.exe).
set "D=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe"
if exist "%D%\Godot_v4.7.2-stable_win64_console.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64_console.exe"
) else if exist "%D%\Godot_v4.7.2-stable_win64.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64.exe"
) else (
  set "G=%D%"
)
cd /d "%~dp0"
echo Using: %G% > input_results.txt
"%G%" --headless --path . -s res://tools/input_test.gd >> input_results.txt 2>&1
echo Finished. Results are in input_results.txt

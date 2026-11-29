@echo off
rem K1: racing line, speed plan and AI driver laps on Kart Silverstone GP, headless; writes k1_results.txt next to this file.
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
echo Using: %G% > k1_results.txt
"%G%" --headless --path . -s res://tools/k1_test.gd >> k1_results.txt 2>&1
echo Finished. Results are in k1_results.txt

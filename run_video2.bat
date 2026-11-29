@echo off
rem Compares game physics with the Club100 onboard video; writes video2_results.txt next to this file.
set "D=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe"
if exist "%D%\Godot_v4.7.2-stable_win64_console.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64_console.exe"
) else if exist "%D%\Godot_v4.7.2-stable_win64.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64.exe"
) else (
  set "G=%D%"
)
cd /d "%~dp0"
echo Using: %G% > video2_results.txt
"%G%" --headless --path . -s res://tools/video_compare2.gd >> video2_results.txt 2>&1
echo Finished. Results are in video2_results.txt

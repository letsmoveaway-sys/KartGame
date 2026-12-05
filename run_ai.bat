@echo off
rem AI opponents test: grid, race, contact, racecraft. Writes ai_results.txt.
set "D=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe"
if exist "%D%\Godot_v4.7.2-stable_win64.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64.exe"
) else (
  set "G=%D%"
)
cd /d "%~dp0"
"%G%" --headless --path . -s res://tools/ai_test.gd > ai_results.txt 2>&1
echo Finished. Results are in ai_results.txt

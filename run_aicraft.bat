@echo off
rem AI driving checks (defending, form, catch-up). Writes aicraft_results.txt.
set "D=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe"
if exist "%D%\Godot_v4.7.2-stable_win64.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64.exe"
) else (
  set "G=%D%"
)
cd /d "%~dp0"
"%G%" --headless --path . -s res://tools/ai_craft_test.gd > aicraft_results.txt 2>&1
echo Finished. Results are in aicraft_results.txt

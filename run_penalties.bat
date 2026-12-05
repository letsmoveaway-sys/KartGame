@echo off
rem Race control / penalties test: Club 100 rules, modes, results ordering, an AI race. Writes penalty_results.txt.
set "D=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe"
if exist "%D%\Godot_v4.7.2-stable_win64.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64.exe"
) else (
  set "G=%D%"
)
cd /d "%~dp0"
"%G%" --headless --path . -s res://tools/penalty_test.gd > penalty_results.txt 2>&1
echo Finished. Results are in penalty_results.txt

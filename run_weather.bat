@echo off
rem Weather test: grip, drying, braking, AI lap times, tyres, 3D scene. Writes weather_results.txt.
set "D=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe"
if exist "%D%\Godot_v4.7.2-stable_win64.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64.exe"
) else (
  set "G=%D%"
)
cd /d "%~dp0"
"%G%" --headless --path . -s res://tools/weather_test.gd > weather_results.txt 2>&1
echo Finished. Results are in weather_results.txt

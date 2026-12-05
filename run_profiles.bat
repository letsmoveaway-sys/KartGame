@echo off
rem Kart profiles: top speeds and sound per profile; writes profiles_results.txt.
rem Kart profiles: top speeds and sound per profile; writes profiles_results.txt.
set "D=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe"
if exist "%D%\Godot_v4.7.2-stable_win64_console.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64_console.exe"
) else if exist "%D%\Godot_v4.7.2-stable_win64.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64.exe"
) else (
  set "G=%D%"
)
cd /d "%~dp0"
echo Using: %G% > profiles_results.txt
"%G%" --headless --path . -s res://tools/kart_profile_test.gd >> profiles_results.txt 2>&1
echo Finished. Results are in profiles_results.txt

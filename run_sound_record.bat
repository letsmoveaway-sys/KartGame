@echo off
rem Records the game's sound (engine, tyres, wind) for every kart profile into sound_clips\*.wav so it can be listened to and measured.
rem Then run: python tools\audio_features.py sound_clips\club100_junior.wav reference\audio\<real clip>.wav
set "D=%USERPROFILE%\Downloads\Godot_v4.7.2-stable_win64.exe"
if exist "%D%\Godot_v4.7.2-stable_win64_console.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64_console.exe"
) else if exist "%D%\Godot_v4.7.2-stable_win64.exe" (
  set "G=%D%\Godot_v4.7.2-stable_win64.exe"
) else (
  set "G=%D%"
)
cd /d "%~dp0"
"%G%" --headless --path . -s res://tools/sound_record.gd > sound_record_results.txt 2>&1
echo Finished. Clips are in sound_clips\

# Karting Game (sim-lite Club100 Junior kart)

A Godot 4.7 (GDScript) karting sim-lite: a Club100 Junior kart driven on **Kart Silverstone GP**
in 3D, with a bicycle-model physics core, a tyre module, kerbs, walls and run-off surfaces,
synthesised engine and tyre sound, and an AI driver that follows a computed racing line.
The track is built from an OpenStreetMap trace (`map.osm`) with estimated LiDAR elevation.
A flat 2D test circuit is still included for physics checks.

## Run
1. Install Godot 4.7 (standard build, not .NET): https://godotengine.org/download
2. Project Manager > Import > select `project.godot` > Run (F5). The main scene is `scenes/main3d.tscn`.

## Controls
| Key | Action |
|---|---|
| W / Up, S / Down | Throttle, brake |
| A / D, Left / Right | Steer |
| R | Reset to the start line |
| C | Cycle camera: chase, behind head, driver view, nose |
| F1 | Cycle handling preset |
| F2 | Track / open arena |
| F3 | Next track |
| F4 | Switch between the 3D view and the 2D top-down view |
| F5 | Assists on/off |
| F6 | Look and feel: photoreal (default) / arcade |
| F7 | Quality: full / lighter (fewer shadow cascades, no SSAO) for slower machines |
| F8 | Hand the kart to the AI driver (follows the racing line) |
| M | Mute engine sound |

Gamepads and wheels work alongside the keyboard (left stick or wheel to steer, triggers for pedals,
A/B as digital throttle/brake). Axis mapping and steering curve are constants at the top of
`scripts/drive_session.gd`.

## Layout
- `scripts/kart_physics.gd`: pure simulation, no nodes. Bicycle model, 120 Hz fixed step.
- `scripts/tyre_model.gd`: the replaceable tyre module.
- `scripts/drive_session.gd`: game state shared by both views: kart, track, lap timing, input (keyboard and pad), handling presets, AI hook.
- `scripts/main3d.gd`: the 3D view: builds the world from track data, kart model, cameras, HUD.
- `scripts/main.gd`: the 2D view (F4).
- `scripts/track.gd`, `track_look.gd`: track data format (centreline, width, elevation) and its visual look.
- `scripts/racing_line.gd`, `ai_driver.gd`: racing line, speed plan and the AI driver.
- `scripts/engine_sound.gd`, `tyre_sound.gd`: synthesised audio.
- `scripts/style.gd`, `driver_rig.gd`, `glb_loader.gd`: photoreal/arcade styles, driver animation, model loading.
- `data/tracks/`: `kart_silverstone_gp*.json` (track, LiDAR elevation, planning data) and `test_circuit.json`.
- `data/lines/`, `data/laps/`, `data/reference/`: racing line, an AI lap log, and Club100 reference speeds.
- `assets/`: kart and trackside props (`.glb`), built with the Blender scripts in `tools/blender`.
- `reference/`: Silverstone layout images and photos, for reference only.
- `tools/`: headless tests and Python mirrors/checks (`sim_check.py`, `racing_line.py`, etc.).

## Checks (Windows)
The `run_*.bat` files launch Godot 4.7.2 and write a results text file next to them. They look for
`Godot_v4.7.2-stable_win64.exe` in your Downloads folder (edit the path at the top of a `.bat` if yours differs).

| Script | What it checks | Output |
|---|---|---|
| `run_tests.bat` | Physics unit test | `test_results.txt` |
| `run_smoke.bat` (also `run_smoke2/3`) | Physics test plus a 3D scene smoke test | `smoke_results.txt` |
| `run_input.bat` | Gamepad dead zone, steering curve, keyboard fallback | `input_results.txt` |
| `run_contact.bat` | Walls, kerbs, surfaces, braking, tyre sound | `contact_results.txt` |
| `run_elev.bat` | Elevation | `elev_results.txt` |
| `run_style.bat` | Photoreal/arcade switch (F6) and trackside furniture | `style_results.txt` |
| `run_sound.bat` | Engine sound synth (also writes `engine_*.wav`) | `sound_results.txt` |
| `run_auto.bat` | Digital autopilot laps per handling preset | `auto_results.txt` |
| `run_k1.bat` | AI racing line and lap on Silverstone | `k1_results.txt` |
| `run_line.bat`, `run_line2.bat` | Racing-line driving tests | `line_results.txt` |
| `run_video.bat`, `run_video2.bat` | Physics vs the Club100 onboard video | `video_results.txt`, `video2_results.txt` |
| `run_perf.bat` | Counts what the 3D scene draws (no timings) | `perf_results.txt` |
| `run_shots.bat` | Renders screenshots from set cameras (needs a window) | `shots/` |

## Status and known simplifications
- Physical constants (mass, wheelbase, weight split, engine curve, gearing, tyre grip, drag) are still placeholders.
- On the current OSM trace and physics, the best possible lap is about 95 s, against about 1:12 on the real video. Track width and grip work should close that gap.
- No weight transfer, no solid rear axle (differential) effect, no tyre temperature or wear.
- The headless tests cannot judge how things look: use F6/F7 and the cameras in the game.

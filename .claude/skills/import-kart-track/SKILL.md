---
name: import-kart-track
description: Import a new UK kart circuit (e.g. Whilton Mill, Warden Law) into KartGame to the same standard as Kart Silverstone GP. Use when Dan says "let's import <track>".
---

# Import a kart track into KartGame (Silverstone GP standard)

Dan has no programming background. Claude writes the code, runs every test itself and reports plain-English results. Work on `main` and push straight to it (Dan's rule, no PRs). After pushing, pull main into `C:\dev\kartgame` on the laptop through remote control so Dan can just drive. Keep `claude/roadmap.md` up to date at the end of every import.

Replace `<slug>` below with the snake_case track name, e.g. `kart_whilton_mill_gp` (layout variant suffix if there is more than one).

## What the Silverstone import produced (the target)
| Item | File |
|---|---|
| Centreline, 2 m-ish spacing, closed loop, `[x, y, elevation]` metres, x east, y = -north, plus `widths` per point | `data/tracks/<slug>.json` |
| Raw LiDAR elevation side file | `data/tracks/<slug>.lidar<year>.json` |
| Planning-adjusted elevation side file (the one the game loads) | `data/tracks/<slug>.planning<year>.json` |
| Exact racing line | `data/lines/<slug>.line.json` |
| AI lap log | `data/laps/ai_<preset>_<slug>.csv` |
| Real speed trace from onboard video | `data/reference/<slug>_speed.json` (Silverstone's is `club100_speed.json`) |
| Raw OSM extract | `map.osm` for Silverstone; for new tracks use `data/osm/<slug>.osm` |
| Layout images, drone photos, onboard frames | `reference/<slug>/`, matched frames in `reference/<slug>_onboard/` |
| Props, trackside furniture | `assets/props/*.glb` built by `tools/blender/build_props.py` |

Elevation JSON keys: `about, source, licence, method, trust, raw_ordnance_datum_m, smooth_ordnance_datum_m, elevation_rel_smooth, stats`. Copy the style of `data/tracks/kart_silverstone_gp.planning2022.json` for the wording and the honest `trust` note.

## Setup (any machine, cloud or laptop)
Cloud: download `Godot_v4.7.2-stable_linux.x86_64.zip` from github.com/godotengine/godot-builds, unzip, run `godot --headless --path . --import` once, then `godot --headless --path . -s res://tools/<test>.gd`. Windows: the `run_*.bat` files look for Godot in Downloads. Python needs numpy, scipy, pyproj. Tests rewrite `data/laps` and create `.import` files: afterwards `git checkout data; git clean -fd data reference` unless the changes are intended.

## Steps (model: S = Sonnet, O = Opus)

### 0. Brief and baseline (S)
Ask Dan only what is missing: which layout (many circuits have several), clockwise or not if unknown, and any onboard video link. Run the existing tests first and record the baseline (Silverstone baseline 2026-12-05: style_test 2 fail, contact_test 5 fail pre-existing; headless/input/k1 pass) so new failures are attributable.

### 1. Find the real circuit facts (O)
Web search: official site, address and postcode, opening date and any rebuild or extension date, layout length, number of corners, direction, surface, width, notable features (bridge, hairpin, elevation change). Record the **circuit's construction/modification dates**, because they decide how to treat LiDAR in step 3. Note the owning local council from the postcode.

### 2. Layout trace from OpenStreetMap (S, O to review)
1. Fetch OSM data for a bounding box around the site (Overpass API or the OSM API `map?bbox=`, as the Silverstone `map.osm` was). Save to `data/osm/<slug>.osm`. Keep the `license`/`attribution` header.
2. Pick the ways tagged as the kart track (look at `highway`, `leisure=track`, `sport=karting`, `note` tags; Silverstone's were `highway=service/unclassified`, `oneway`, `note='super super wide'`). Join them into one closed loop. If OSM is missing or wrong, trace from the layout image or satellite view and say so.
3. Convert lat/lon to local metres: equirectangular about a chosen origin, x east, y = -north (Silverstone origin 52.0752, -1.0184). Resample to roughly 4 m, write `[x, y, 0]` points. Check the loop length against the real published length (Silverstone: 1,375 m traced vs 1,377 m real) and flag differences over about 2%.
4. Set direction of travel and start/finish from the onboard video or official layout. The start line is point 0.
5. Record the origin lat/lon in the JSON `name`/`about` text; later steps need it.
6. Licence: OSM is ODbL. Credit "(c) OpenStreetMap contributors" in the track JSON name/about and in README. If release ever comes up, remind Dan that circuit names/logos need permission.
(`tools/gen_test_track.py` is the format example. There is no committed OSM-to-JSON script yet: write `tools/osm_to_track.py` the first time and keep it, so later imports reuse it.)

### 3. Elevation (O)
This is the step that needs judgement. Silverstone's came from LiDAR plus planning documents.
1. **LiDAR.**
   - England: Environment Agency LIDAR Composite DTM 1m via the Defra Data Services Platform WCS (coverage `13787b9a-26a4-4775-8523-806d13af58fc__Lidar_Composite_Elevation_DTM_1m`). Wales: DataMapWales / Lle (Welsh Government LiDAR). Scotland: Scottish Remote Sensing Portal. Check the survey year for the exact area.
   - Convert centreline to OSGB36 British National Grid (pyproj Helmert, accepts about 2-5 m error), bilinear-sample the DTM at each point. Output `<slug>.lidar<year>.json` with raw heights in metres above Ordnance Datum, a smoothed version (circular 9-point median, about 14 m gaussian, 6% gradient limit) and `elevation_rel_smooth` (smoothed minus its first or lowest value, as in the Silverstone file), with stats.
2. **Compare LiDAR date to construction date** (from step 1). If the circuit existed when the LiDAR was flown, LiDAR is the as-built ground: trust it more, and the planning step is optional. If the circuit was built or reshaped after the flight, LiDAR shows the old ground: do step 3.
3. **Planning permissions (the Silverstone trick).** Search the council's planning portal (and Google) for the circuit address, "kart" and the operator's name. The Silverstone case was West Northamptonshire Council application `WNS/2022/1517/MAF`. Pull everything useful: committee/officer report, topographical survey drawings, site sections, drainage strategy (these carry spot levels in m AOD), cut-and-fill or earthworks statements, landscaping drawings, conditions about finished levels. Use the Claude browser tools; portals often need cookies accepted and have no direct PDF links. Download documents and read them. Log every document reference in the file's `source`.
4. **Adjust.** Silverstone's rules: runs where the edge is steeper than 10% and the median is above the surrounding ground are made ground (an old mound), replaced by linear interpolation between the ground either side; keep real features the documents confirm (an old dip under a bridge kept at its documented level); then circular 9-point median, 6 m gaussian, 6% gradient limit. Output `<slug>.planning<year>.json` with `mound_runs_removed` if any. Write an honest `trust` note (Silverstone: MEDIUM overall shape, LOW detail; planning gave no finished track levels). Never claim an as-built survey.
5. If no LiDAR or documents exist, use flat elevation and say so.

### 4. Wire the track into the game (O)
Currently `scripts/drive_session.gd` has a hard-coded `TRACK_PATHS` list and a single `LIDAR_PATH` applied only when `index == 0`. First import beyond Silverstone: generalise this (a per-track elevation path, e.g. a `"elevation_file"` key in the track JSON, read in `load_track`), keep Silverstone's behaviour identical, add the new track to `TRACK_PATHS`, and check F3 cycles through it. `tools/elevation_test.gd` reads `DriveSession.LIDAR_PATH`: update it to cover each real track. Do this once, then later imports only add data.

### 5. Width (O, then S)
`python3 tools/make_widths.py data/tracks/<slug>.json [speed_json]` adds `widths`. The Silverstone version estimates width from the onboard speed trace (9.5 to 12 m). For a new track, first use real width from layout images, satellite imagery or official figures (the script's own comment says to replace estimates with measured values); the script needs its speed-trace and "hold at max around the start straight" assumptions reviewed. Never leave a flat 8 m.

### 6. Reference material (S)
- Layout images and drone photos into `reference/<slug>/` (reference only; note source and licence in a short `reference/<slug>/SOURCES.md`).
- Onboard video: with Dan's link, pull frames every ~3 s (browser or yt-dlp if the network allows), note lap time and the speed trace by reading speedometer/GPS overlays or timing landmarks, and save `data/reference/<slug>_speed.json` in the format of `club100_speed.json`. Matched driver-eye frames go in `reference/<slug>_onboard/` as Silverstone's `reference/m1a/real_<distance>.png`.
- Other photos and Street View style references for trackside look (kerb colours, barrier types, buildings).

### 7. Racing line and AI lap (S, run; O if it fails)
`python3 tools/racing_line.py data/tracks/<slug>.json` writes `data/lines/<slug>.line.json`. Then run `tools/k1_test.gd` against the new track (it needs its track index set; update it to loop over real tracks). Silverstone's AI best lap was about 95 s against 1:12 real: a gap above about 15% means width, grip or track geometry needs checking, record the gap honestly. Save the lap log to `data/laps/`.

### 8. Kerbs, run-off, walls, props (O to choose, S to build)
The game builds kerbs, gravel/painted run-off and tyre walls automatically from the centreline and corner curvature (`track_look.gd`, `main3d.gd` `_build_tyre_walls`, `_build_props`). Check a few things per track from photos: barrier type (JSON key `"wall"`, default `"tyres"`, or concrete), whether kerbs sit on the right corners, run-off type, start/finish gantry position and clubhouse/pit position (`main3d.gd` places the clubhouse relative to the start line), lamp posts, ad boards, marshal posts. For anything missing or different (a bridge, a specific building) make a new prop with Blender (step 9). Do not hand-edit large generic code for one track unless the JSON key route fails.

### 9. Blender assets (O design, S run)
Scripts in `tools/blender` (`build_props.py`, `kh_helpers.py`) build the `.glb` props via the Blender MCP on Dan's laptop. Reuse existing props first. Export new ones to `assets/props/`, 1 unit = 1 m, front along +X (see `_yaw_facing`), licences for any downloaded asset in `assets/textures/CREDITS.md` (Poly Haven is CC0).

### 10. Visual check (S)
`run_shots.bat` needs a real window, so run it on the laptop through remote control, or get Dan to look in-game. Add matched shots to `tools/shots.gd` for the new track (start line, first corner, a straight, the overview) and compare with reference frames. Headless tests cannot judge looks.

### 11. Tests that define "done" (S)
Run all of these on the new track, plus the baseline ones, and fix anything new:
- `tools/elevation_test.gd`: file matches the point count, range and steepest gradient are sane (Silverstone: range under 8 m, steepest under 6%).
- `tools/headless_test.gd`, `input_test.gd`, `smoke3d.gd` (3D scene builds on the new track), `contact_test.gd` (walls, kerbs, surfaces), `style_test.gd`, `autopilot_test.gd` (a lap per handling preset completes), `k1_test.gd` (AI lap), `perf_count.gd` (draw counts not much worse than Silverstone).
- Loop length within about 2% of the real length; start point and direction match the video.
- `git status` shows only intended files; no stray `.import`/lap noise.

Done means: track in the F3 cycle, elevation loaded with an honest trust note, widths measured or clearly labelled estimate, racing line and AI lap saved, tests above pass (or fail only where the Silverstone baseline already failed), reference material and sources recorded.

### 12. Ship (S)
Update `claude/roadmap.md` and the README (track list, ODbL credit). Commit to `main` and push (retry network errors). Then pull `main` into `C:\dev\kartgame` on `DESKTOP-8EU6SQS` via remote control. Tell Dan the result in plain English: what was sourced, how much is estimated, lap time gap, anything he should look at in-game.

## Tracks queued (Oli, Junior Club 100 North 2027)
Glan y Gors, Warden Law, Rowrah, PFI, Whilton Mill, Three Sisters. For each, start at step 1: identify the exact circuit, layout and council (for Wales, LiDAR and planning come from Welsh sources, not the EA/English council).


## Lessons from the six Club 100 North imports (2026-12-05) - these correct or extend the steps above
- **The cloud sandbox cannot reach OSM, Overpass, Defra, DataMapWales, council sites or YouTube.** Run those fetches on Dan's PC through the remote-control session (it can also pip install, run yt-dlp, view images). Everything after the fetch (trace, elevation, racing line, tests, screenshots with `xvfb-run`) runs fine in the cloud.
- **Tools that now exist** (use them, do not rewrite): `tools/fetch_osm.py` (Overpass around a point), `tools/osm_to_track.py` (join ways, clockwise/anticlockwise report, `--start auto|--start-index`, `--smooth` for sparse nodes, `--about`, `--elevation-file`), `tools/fetch_lidar.py` (England WCS) and `tools/fetch_lidar_wales.py`, `tools/lidar_to_elevation.py` (sample, median 9, gaussian, 6% limit, honest trust text), `tools/register_osm_map.py` (ICP fit of OSM ways onto a layout map image, tells you which ways are the circuit), `tools/measure_track_width.py` (width from aerial tiles), `tools/track_shots.gd` (`KG_TRACK=<index>` screenshots), `tools/tracks_test.gd` (every real track: length, elevation, AI laps), `tools/kart_profile_test.gd`.
- **OSM quirks:** circuits are often split into many short open ways, tagged `sport=motor` as often as `sport=karting`, with several layouts overlaid (Zulu/National shortcuts, pit lanes, junior loops). Do not guess: register the ways onto a KartSim/club layout map (`register_osm_map.py`), list the ways of the layout you want in driving order, and pass them to `osm_to_track.py --ways`. Chord ways with 2-3 nodes cut curves by 4-6 m; `--smooth` helps on sparse traces (Glan y Gors, 13 m spacing).
- **Published length is often nominal.** Whilton Mill: OSM 1049 m, published 1190-1200 m; the onboard lap time times the HUD speed says 1020-1050 m. Check with an onboard before trusting either, and put the measured length in `REAL_LENGTH` in `tools/tracks_test.gd`.
- **Direction, start/finish and width must be researched, not guessed:** an onboard video with a live mini-map HUD settles direction; its lap timer reset settles start/finish to about 15 m; width comes from aerial tiles (0.2-0.4 m/px) measured with `measure_track_width.py` (excludes kerbs and run-off, so add about 0.5-1 m of kerb). Record each answer and its confidence in `claude/tracks/<slug>_research.md`.
- **LiDAR:** England EA composite DTM tiles are annual; the National LIDAR Programme index gives the flight date. A DTM keeps bridge decks (PFI flyover shows as +3.5 m on the profile). Wales: DataMapWales WFS tile catalogue, 1 m DTM, no login. Scotland not yet done. If the circuit existed at the flight date no planning-document pass is needed.
- **Track JSON naming:** `name` must be SHORT (the menu shows the text before the first " ("), put address and caveats in `about`. `elevation_file` points to the side file; `kart_profile` names the venue kart (see below).
- **Venue look (JSON `"look"`):** `{"dry": 0..1, "tarmac": 1.0-2.0, "tyres": "full|sparse|none", "trees": "belts|none", "lamps": true|false}` so open airfields (Rissington: straw grass, light patched tarmac, no tree belts, few tyres, no floodlights) do not look like wooded Silverstone. Always render the track, compare with the onboard contact sheets in `reference/<slug>/`, and fix the biggest differences before pushing (Dan's standing rule: never ship anything visual without reviewing it).
- **Layouts:** a venue often has several; Three Sisters is one tarmac circuit with Full 1473 m, Club 1069 m, Junior 685 m and Cadet 375 m loops built from ways plus short hand links. Pick the one the series uses (Club 100 Cadet and Junior at Three Sisters most likely run the Junior 685 m, unconfirmed).
- **Non-Club-100 venues have their own karts.** Add a profile in `scripts/kart_profiles.gd` (mass, torque curve, ratio, clutch, grip multiplier, engine kind for the sound) with the source and ESTIMATE marks, set `"kart_profile"` in the track JSON, add its top speed to `tools/kart_profile_test.gd`. The menu Setup > Kart can override. Club 100 Junior stays the default and is unchanged.
- **Indoor venues (TeamSport etc.):** no OSM trace of use, no LiDAR (flat floor, possible ramps/flyover from published descriptions), no sky or trees. Take the layout from published track maps or video, trace the centreline from the map image, track JSON keys `"environment": "indoor"` (scripts/indoor_venue.gd builds a warehouse shell with roof trusses and light strips, no terrain, sky, trees or scenery, flat roof-light lighting) and `"wall_offset": 1.0` (barrier distance beyond the tarmac edge; collision and 3D both read `track.wall_offset`, outdoor default 6 m). Preview any track indoors with `KG_INDOOR=1 KG_TRACK=<i>` in `tools/track_shots.gd`. First cut: plain boxes, no pit building, no multi-level floors or ramps yet. Low-grip floor comes from the kart profile. Lengths are published per venue.
- **Baseline for tests (2026-12-05):** all suites pass on main (physics, contact 79, input 57, sound 26, style 39, menu 28, AI 44, K1 29, polish, tracks, profiles).

## Honesty rules
Record in each data file what is measured, what is estimated and what is guessed. Say when a source is missing. Do not invent planning levels or lap times.

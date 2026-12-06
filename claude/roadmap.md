# KartGame roadmap

Standing rules: push straight to main (no PRs); keep this file current; each plan says whether Sonnet or Opus does a step; show Dan before/after screenshots after each visual pass; run tests and Godot checks (run_*.bat) ourselves.

## M1a: match onboard video (realism is Dan's top priority)
Reference frames: reference/m1a/ (laptop only, git-ignored). Game shots: run_shots.bat -> shots/ref_pov_*.png.
- [x] Onboard camera matched: pitched ~14 deg down, 0.64 m up (Sonnet)
- [x] Overcast cloud sky, lighter tarmac (Sonnet)
- [x] Grass run-off beyond kerb, tyre walls moved back 2.5 -> 6.0 m (Dan approved) (Sonnet)
- [x] Darker patchy grass, plain white concrete kerbs, tarmac repair patches (Sonnet)
- [x] Broader, flatter kart nose (rebuilt with Blender, headless: blender --background --python-expr exec build_kart.py). LOD models not rebuilt yet. Driver's shoe still not modelled (Opus)
- [x] Distant blue building recoloured to muted grey; lamps and tyre wall spacing checked against real frames and left as is (Sonnet)
- [x] FOV checked: framing matches; remaining edge-line difference is the real kart sitting left of centre (not a lens issue)
- [x] Oak trees rebuilt: ~40 smooth-shaded leaf clumps each (3.2k-3.7k tris), softer canopies. Pines unchanged. Next level would need alpha leaf textures (Sonnet)

## Physics: real values (done 2026-12-05, details in claude/physics-values.md)
- [x] Clutch engagement at 4000 rpm (lock-up 7000 is a guess) (Sonnet)
- [x] Rear-only brakes; tyre grip raised so it still stops at about 0.9 g (Sonnet, tuning with Opus-style reasoning)
- [x] Power refit on the speed trace envelope (0.48) and drag (cda 0.50) (Opus-style fit, done by Sonnet)
- [x] 140 kg CIK stand-in weight, 1.045 m wheelbase
- [ ] Confirm Club 100 Junior weight, sprockets and rev limit with the club or off Oli's kart (Dan, Sonnet drafts the message). Flagged in KartPhysics.UNCONFIRMED_VALUES
- [ ] Read the Rotax power graph into a real torque table (Sonnet)
- [x] The 5 contact_test failures fixed: 3 checks were out of date (flick time at 90 km/h, run-off hop, glance measured through grass drag); lively preset lowered to cg 0.13 so rear-only braking does not spin it (Sonnet)

## Physics: depth (done 2026-12-05, all numbers are estimates to feel out, tools/physics_test.gd)
- [x] Solid rear axle: inner rear wheel lifts at 1.0-1.3 g (visible in 3D), axle scrub resists turning in slow corners (Sonnet)
- [x] Marbles: off-line grip loss at the edges of the tarmac, HUD shows MARBLES (Sonnet)
- [x] Tyre temperature (best 55 C) and wear, shown on the HUD (Sonnet)
- [ ] Tune with Oli driving: lift onset, marble amount, how fast tyres wear (Dan and Oli)
- [ ] Marbles that build up lap by lap and sweep clean on the racing line, instead of a fixed setting (Opus)

## Lap time vs the onboard video (2026-12-05, Sonnet)
AI balanced flying lap: 84.4 s -> 75.2 s against the video's 72.0 s (+3.2 s). Lively 74.0 s, forgiving 76.4 s. Nothing here was AI or power: top speed is 95 vs 93 km/h.
- Finding: comparing the video speed with the track's corner curvature (smoothed over 12 m, speed trace already aligned best at shift 0) says the real kart pulled about 1.7 g at the 95th percentile and up to about 2.1 g. The old 1.5 g grip was too low. Raw 2 m curvature spikes had looked like 3-5 g and misled the first analysis; they are noise in the traced line.
- Done: tyre grip x1.5 (KartPhysics.GRIP_SCALE; cornering limit about 2.2 g), the speed plan no longer promises more braking than the pedal gives (1.1 g, video 1.13 g). Lively preset retuned (cg 0.12, front B 11, mu 1.6) so it still does not spin.
- [ ] Last 3 s: probably kerb use, a shorter real line and driver skill; check against Oli's GPS laps when we have them (Opus)
- [ ] Fine-tune the pace levels if the AI feels too fast or slow in a race (Dan)

## Driver model (2026-12-05, Sonnet; Blender pipeline now also runs in the cloud with `pip install bpy`, set KG_ROOT, run build_kart.py then build_lods.py in one process)
- [x] New driver: black suit with red yoke, belt, side panels and arm stripes; white helmet with red crown stripe, side swoosh, orange mirrored visor, vents and spoiler; black gloves with red back stripe and fingers wrapped on the rim; tall black boots with red toe cap, heel tab and grey sole; legs split into Leg_L / Leg_R. Driver is about 40k tris (was about 60k), full kart 134k (was 144k), LOD1 27k, LOD2 8k
- [x] Posing (scripts/driver_rig.gd): lean into corners up to 8 deg, shoulders turn with the wheel, weight shifts sideways, head looks into the turn, throttle foot (right) and brake foot (left) press, arms follow the wheel with IK. Head-dip tuck follows kart.tuck (head down, torso forward, elbows in). AI karts within 28 m use the same rig
- [x] Driver-view camera looks down a little more (tilt -0.22) so the boots show beside the steering column. Screenshots: run_driver_shots.bat (tools/driver_shots.gd)
- [x] Neck brace and a shaped full-face helmet (jaw, brow, big visor with pivots, vents) added. Suit, gloves, boots and helmet paint baked into real textures (build_driver.py texturise(): unwrap, evaluate the design per texel), so panels and stripes are crisp; AI karts recolour the red in those textures. Kart: round front and rear number plates, glossier paint (rough 0.30, clearcoat 0.85) (Sonnet)
- [ ] Sponsor logos and a back number on the suit; nose and bumper shapes still smooth lofts, could be rounder against Club 100 photos (Sonnet)
- [ ] Real-hardware fps check with 11 AI (Dan)
- [ ] Club 100 Facebook photos as reference: the browser was logged out (login wall), so not used. Dan can sign in once in the built-in browser, then Claude can study Junior liveries, suits and helmets

## Game
- [x] Main menu on launch, pause menu (Esc / P), saved settings; HUD track map with markers ready for AI and ghost (Sonnet). Test: run_menu.bat; screenshots: run_menu_shots.bat. Menu look follows photoreal/arcade. Adding a path to DriveSession.TRACK_PATHS makes a new track appear in the menu automatically.
- [ ] Menu follow-ups: remap controls, lap/race-mode options, track pick shows best lap (Sonnet)
- [x] AI opponents (2026-12-05): Setup has Opponents (0-11), AI pace (Rookie/Club/Fast/Pro) and Start (Front/Middle/Back). Grid start with lights, held until lights out; each AI is a full KartPhysics kart on the K1 line with its own speed, preferred line, aggression and rare mistakes; they pass or follow, and bump and rub (kart-to-kart contact with the player too); standings panel (position, lap, gaps) and map markers; 3 LOD models with recoloured liveries; engine voice per kart. Files: ai_kart.gd, ai_field.gd, ai_visuals.gd, race_hud.gd; tests run_ai.bat (26 checks), screenshots run_ai_shots.bat (Sonnet wired it, Opus-style racecraft logic written by Sonnet)
- [x] Race length (Setup: Free practice / 3 / 5 / 8 / 10 laps), chequered flag banner, results screen (positions, race time, gaps, best laps, Restart / Main menu); the AI rolls your kart on after the flag and slower karts fill in live. Tests: run_ai.bat (35 checks incl. a 2-lap race) (Sonnet)
- [x] Slipstream and tuck (2026-12-05): kart behind another loses up to 22% air drag (gone beyond ~9 m or 1.3 m off line, builds over 0.25 s; HUD shows TOW %), about +1.2 m/s top speed nose to tail. Tuck: hold Left Shift / D-pad down, 6% less drag (about +0.3 m/s), head comes up when braking or steering hard; HUD shows TUCK. AI tuck on straights and sit in the tow, pulling out about 3-4 m back. Both numbers are ESTIMATES to feel out. Driver-model hook: kart.tuck 0..1 (DriverRig leans and dips the head; AI karts dip the helmet node) - the driver-model thread can replace the pose (Sonnet)
- [ ] AI follow-ups: penalties-free contact tuning with Oli, defending lines, pit-free restarts, tyre wear differences, faces/names from real club grids (Opus for racecraft)
- [x] Sound polish pass (2026-12-05, Sonnet; synth built in code, tuned by test not by ear): wind and chain whine plus a clutch clunk as revs cross 4,000 rpm (scripts/ambient_sound.gd); per-kart engine voice with distance, pan and Doppler for AI karts (scripts/kart_voice.gd); Settings has Engine / Tyres / Wind mix sliders. 26 checks in run_sound.bat cover engine, tyres, gravel vs grass, kerbs, walls, wind, clunk, Doppler. Engine tone was already fitted to the onboard video audio.
  - AI hook: `var v := KartVoice.new(); add_child(v)` then each frame `v.update(kart_physics, world_pos, world_vel, cam_pos, cam_vel)`
- [ ] Sound: tune by ear with Dan (squeal, kerb, wind levels are guesses; no tyre reference recording), wheelspin/lockup squeal (Dan listens, Sonnet adjusts)
- [ ] GPS ghost and coaching
- [x] Season mode (2026-12-06, Opus-style design, Sonnet built): Main menu > SEASON. Club 100 North 2027 Junior Super-Lightweight: 7 rounds on the real dates (Glan y Gors 3 Apr, Rowrah 9 May, PFI 30 May, Whilton Mill 13 Jun, Warden Law 17 Jul, Three Sisters 24 Oct, Warden Law 6 Nov), each Practice, Qualifying, Pre-Final, Trophy Final (format and best 10 of 14 finals from club100.co.uk). Grid: Pre-Final from qualifying, Final from the Pre-Final result. Points 50/47/45/44 then -1 a place, ties by most wins then seconds then first differing result (2021 Club100 rules PDF: the 2027 Junior regulations are still "coming soon", so these are assumptions; the table lives in data/seasons/club100_north_2027.json). Shenington Academy days not scored and not in the game. Practice/qualifying rank by best lap with no penalties; races use the season's penalty mode and penalties carry into the stored result. Session length Short/Standard/Real (11 min). Hub with START / SIM THIS SESSION (AI result for you from your pace so far) / standings (drops in brackets) / calendar with results / new season; autosaves to user://season.json after each session, resumes from the menu. Results screen shows a POINTS column and CONTINUE. Files: scripts/season.gd (rules, no scenes, Story mode can reuse: definition JSON + state), season_flow.gd (session setup), season_screens.gd (menus); DriveSession got field_seed, grid_order, rank_by_best, settle_all; AIField.apply_grid. Test: run_season.bat (tools/season_test.gd, 53 checks incl. a simulated 28-session season and real 4-kart sessions); screenshots run_season_shots.bat. Open: Three Sisters layout is the Junior loop (unconfirmed by the club); weather per round; AI team names; DNS and black-flag zero points; mid-session save (a quit session restarts); Story mode can build on Season.new_game with a different definition.
- [ ] Optional arcade look and VR
- [ ] Story mode (Dan, approved 2026-12-05, after Season mode, penalties and the GPS ghost; do not start yet). Mirrors Oli's real path: 1) Club 100 arrive-and-drive (no money, learn racecraft, earn reputation and points); 2) first owner kart, a used chassis and engine on a budget with running costs (tyres, rebuilds, entry fees); 3) upgrades and setup with real physics effects (sprockets, tyre pressures, axle stiffness, new tyres); 4) coaching sessions using the GPS ghost to show where time is lost; 5) regional then national (Super One, Kartmasters) then international, with sponsors funding the budget. Opus for design, Sonnet to build
  - Extra tracks it needs (use the import-kart-track skill): UK national circuits: Larkhall, Fulbeck, Clay Pigeon, Shenington, Kimbolton, Llandow, Buckmore Park, Rye House, Wigan Three Sisters (done), Lydd, Ellough Park, Hooton Park, Whilton Mill (done), PFI (done), Rowrah (done), Glan y Gors (done), Warden Law (done) and others on the Super One / Kartmasters calendars. International: Lonato, Genk, Le Mans (Alain Prost), Zuera, Sarno, Adria, La Conca, Kristianstad and others on the CIK-FIA / WSK calendars. Non-UK tracks need other elevation sources (Italy, Belgium, France, Spain open DEMs) and other OSM conventions; kart profiles for international classes (OK-Junior, OK, KZ2, X30)
- [ ] Installable Windows app (Dan, 2026-12-05, once the game is in good working order, do not start yet): Godot Windows export plus an installer with a desktop shortcut and uninstaller; save games in the user folder (season progress, settings, best laps, ghost laps; settings already use user://settings.cfg); version number and update path; code signing question for later. Sonnet builds, Opus decides the save format

## Tracks
Import with the skill in .claude/skills/import-kart-track:
- [x] Kart Silverstone GP
- [x] Warden Law first cut (2026-12-05, Sonnet): OSM trace 1098 m vs 1200 real, start/finish and 8 m width are guesses, flat (no LiDAR yet). Notes: claude/tracks/warden_law.md. Test: run_tracks.bat (tools/tracks_test.gd, every real track); screenshots: tools/track_shots.gd (KG_TRACK=index)
- [x] Whilton Mill International first cut (2026-12-05): layout matched to KartSim 2024 map, OSM 1049 m vs 1190 real, 2018 LiDAR (range 6.2 m), AI lap 60.3 s; direction, start/finish and 8 m width are guesses. claude/tracks/whilton_mill.md
- [ ] Glan y Gors, Rowrah, PFI, Three Sisters (OSM thin or missing, need hand tracing)
- [ ] Added by Dan 2026-12-05, after the six: Daytona Tamworth (outdoor? check), then indoor TeamSport Sheffield, Leeds, Nottingham (no OSM/LiDAR: published layout maps or video, build an indoor building around the track; flat floor)
- Cloud sandbox cannot reach OSM, LiDAR or council sites: data fetches run on Dan's PC through remote control (tools/fetch_osm.py, tools/fetch_lidar.py)

## Known issues
- The weave spins were fixed by the speed-scaled steering flick (steer_flick_speed_k=2).
- Autopilot/line-drive laps currently struggle on the Silverstone GP track (not caused by M1a).

## Review follow-up: items 2 to 5 (2026-12-05)
A review of the whole game found: strong physics and AI, but slow on an integrated GPU, a debug-looking first screen, a look that is clean but toy-like, and little sense of speed. This pass:
- [x] Frame rate (Opus-style profiling, done by Sonnet): measured on Dan's laptop (Ryzen 7 4700U, 1280x720, vsync off, 12-kart race): full quality 21 fps -> about 30 fps, light 33 (vsync-capped) -> about 44 fps. The cost was SSIL (about 8 ms, now off), TAA (8-10 ms, now FXAA), MSAA (about 3 ms, off), full-size SSAO (now half-resolution) and tree shadows (off in light). Probe: tools/fps_probe.gd (windowed, vsync off). Still open: cull or simplify far AI karts, a real auto-quality pick on first launch, a profile of the CPU side (a solo kart still tops out near 35 fps at full quality).
- [x] First-run polish: new player HUD (scripts/driver_hud.gd: speed and rev bar, lap time, last, best, MARBLES/TOW/AI flags, controls hint for the first seconds); the developer text block is off by default (Settings > Telemetry text brings it back; old saved settings are reset once); Setup and Controls screens scroll instead of running off a 720p window.
- [x] Realism (first cut, Sonnet): run-off grass muted to dark olive, grading less saturated and a little more contrast. Still open and bigger: kart paint, kerb ribbing, tree shapes, tarmac wear, buildings with detail (Opus for art direction, Sonnet for assets).
- [x] Sense of speed (Sonnet): constant engine and road buzz on the camera (onboard stronger than chase), edge vignette that grows with speed (photoreal only). Numbers are guesses to feel out with Dan.
- Tests: run_polish.bat (14 checks, tools/polish_test.gd); screenshots: tools/polish_shots.gd. All older suites still pass (physics 41, contact 79, input 57, sound 26, style 39, menu 28, AI 44, K1 29).
- [x] Frame rate round 2 (Sonnet): profiling with a script-timer probe showed the 11 AI engine voices (synthesised in script, about 0.7 ms a frame each) were about half of the opponents' 10 ms CPU cost. Only the nearest 3 karts within 90 m now get a voice (scripts/ai_visuals.gd MAX_VOICES, VOICE_RANGE); AI visuals update went 11 -> about 4.5 ms a frame. Still open: full-size SSAO is still about 8 ms on this iGPU (a middle quality tier or an SSAO-free default would give about 45 fps), and the player's own engine synth costs about 1 ms.
- [x] Kart paint (Sonnet): livery red darkened from 0.69, 0.075, 0.125 to 0.52, 0.045, 0.085 in tools/blender/kh_livery.py; kart.glb and both LODs rebuilt headless (`blender --background`, KG_ROOT set, build_kart.py then build_lods.py in one process); AI karts recolour from the same texture. Driver suit red is still vertex-painted and a little bright. Still open: kerb ribbing, tree shape, building detail.

## Second review pass (2026-12-05, Sonnet)
Re-ran everything after the realism and frame-rate work. All suites pass (physics 41, contact 79, input 57, sound 26, style 39, menu 28, AI 44, K1 29, polish 16, elevation, smoke).
- [x] Realism pass 2: weathered kerb concrete (no fresh white), faint film grain on the picture (photoreal only), deeper kart paint (see above).
- [x] Quality tiers: Full / Balanced / Light (F7 cycles, Setup selector; old saved "light" is migrated). Frame times on the laptop in a 12-kart race, vsync off: full about 32 fps, **balanced about 45 fps (new default)**, light about 57 fps. Balanced drops only SSAO (about 8 ms on this iGPU).
- [x] Repo hygiene: k1_test writes its lap log to user://laps and sound_test writes its wavs to the Godot user folder, so running tests no longer changes tracked files.
- [ ] Still the biggest gaps (objective): nobody has driven it by feel yet (Dan and Oli); main3d.gd is about 2,200 lines (split world / kart / camera / HUD, Opus with the tests as a net); sound is synthesised and untuned by ear; AI laps are all within about 2 s and never defend; one real track (Club 100 North track mapping is in its own thread); trees, buildings and tarmac wear are still low-poly and clean.

## Weather (2026-12-06, Sonnet built it; tuning numbers are estimates, tests in run_weather.bat, shots tools/weather_shots.gd)
- [x] Setup: Weather (Dry / Damp / Wet raining / Drying starts wet), Sky (Auto / Sunny / Overcast / Rain), Tyres (Auto / Dry slicks / Wet tyres); saved in settings, changing restarts the race. Indoor venues ignore the weather (scripts/weather.gd holds the state, session.weather)
- [x] Grip (estimates, no published kart wet-grip data found): slick 1.0 dry, 0.50 in a full wet, aquaplanes in puddles (about 0.2); wet tyre 0.84 dry track, 0.70 full wet. Wet tyre is softer: overheats (164 C in the test minute) and wears about 12x faster on a dry track; water cools tyres (slicks run about 10 C cooler in the wet). Tarmac water is per wheel: the racing line (middle) dries first, puddles lie off it, painted kerbs/run-off go slick (-35%), grass -30%. Rain washes the marbles away
- [x] AI: starts on the right tyres, plans speeds for the grip on the line (3% more cautious when wet), re-plans as the track dries and swaps to slicks when dry enough (no pit stop modelled). Lap deltas on Silverstone GP (AI Pro): damp +4%, wet on wets +12%, wet on slicks +27%, braking 79 km/h: 22 m dry, 27 m wets, 35 m slicks
- [x] Looks: rain sky and sunny sky (procedural), dim light and fog in rain, no sun shadows in rain, wet sheen on tarmac and kerbs, 10 puddles per lap with rain rings, darker wet grass, falling rain (GPU particles), drops on the lens in the driver and nose views (not chase), spray behind the player and the nearest AI karts, rain and tyre-spray sound (synthesised), HUD line (WET / tyre / grip %)
- [ ] Pit stop or tyre change in a drying race (the player picks tyres once at the start, the AI swaps instantly) (Sonnet)
- [ ] Check the Club 100 wet tyre (name, grip) and real wet lap deltas from Oli's GPS laps; tune grip, drying time and puddle count with Dan and Oli (Dan)
- [ ] Rain intensity changing during a race (showers), thunder-free; wipe-off of drops with speed, drops on the visor in the helmet view; spray from the player in the nose view (Sonnet)
- [ ] Review against real wet footage: only thumbnails of Club 100 wet onboards could be viewed (video frames are blocked in the browser); the look was matched to those (mid-grey wet tarmac with sheen, bright grey sky, vivid wet grass). Watch a real wet lap with Dan and compare spray and drop density
- [ ] Real-hardware fps check with weather on (Dan's laptop; run tools/fps_probe.gd with weather 2)

## AI driving and replay (2026-12-05, Sonnet)
- [x] AI racecraft: quick karts close behind are defended against (one move towards the chaser's side, then a cool-down; not for timid drivers, never weaving); each driver's pace wanders about 1.2% and the field eases or pushes up to 2% with the player's gap so races stay close. Test: run_aicraft.bat (11 checks).
- [x] Replay with cinematic cameras (scripts/replay.gd): records every kart at 60 Hz (up to 5 min) and replays through the live karts so models, wheels and sounds work unchanged. Pause menu > WATCH REPLAY (last 30 s), results screen > WATCH REPLAY (whole race). Keys: Space pause, Left/Right skip 5 s, Up/Down speed (0.25x to 4x), Tab driver, 1-6 lock a shot, 0 auto, Esc exit. Shots: TV pan, chase, onboard, helicopter, low front, tracking; the auto director cuts between them. Test: run_replay.bat (17 checks); shots: tools/replay_shots.gd. Note: the onboard shot is a nose-style view; the driver's helmet view is its own design, not matched to the reference footage.
- [x] Trees, buildings and worn tarmac (Sonnet, first cut): every tree gets its own tint (darker, lighter, some yellowing or autumn brown; arcade autumn colours still apply and photoreal restores); the hall and workshop have a plinth, roof edge, cladding ribs, window bands or roller doors and roof units (_dress_building); the tarmac shader adds hairline cracks, dusty edges, grit off the racing line and bleached patches. Screenshots: tools/number5_shots.gd (KG_TAG=before|after). Still open: real tree and building models, wear that follows the real surface, a proper clubhouse interior.

## Club 100 penalties (2026-12-05, Sonnet)
- [x] Researched the real Club 100 rules (2021 rules PDF, claude/club100_penalties.md). Findings: no penalty points, no bumper/nose-cone penalty; sanctions are black and white warning flags, position deductions, black-flag stop/go and exclusion.
- [x] Race control (scripts/race_control.gd): track limits, contact fault (rear-end / turning in / racing incident) judged 2.5 s later for gained place, run wide or stopped, blocking, jump start. Applies to the AI too. Setup > Penalties: Off / Lenient / Club 100 strict (default Lenient). Seconds go on the race time, places drop the kart in the results.
- [x] HUD flag banner (black and white, black), warning strip, feed of all penalties; results screen PENALTY column and RACE CONTROL list; each row has WATCH to open the replay 5 s before the incident. Test: run_penalties.bat (36 checks)
- [ ] Yellow flags with no overtaking, spins under yellow, cutting the circuit, blue flags, AI jump starts and AI that respects flags (Opus for the AI side)
- [ ] Check the Junior regulations when Club 100 publishes them (the page said "coming soon"); tune thresholds with Oli driving (Dan)

## Overnight verification (2026-12-06, Sonnet)
- [x] Every headless suite re-run on current main (physics 41, contact 79, input 57, sound 26, style 39, menu, polish 16, AI, AI craft 11, K1 29, replay 17, penalties 36, tracks, kart profiles). Fixes: the solo-race time bound in ai_test (lap now faster than 80 s); `godot --headless --import` is needed once after a pull that adds a class_name script (IndoorVenue), or tests fail to parse.
- [x] Real windowed launches (tools/real_run.gd, finish_run.gd, nose_shots.gd): all 9 tracks load and race with 5 AI karts, pause menu, replay and Esc back work; a 2-lap race reaches the flag, results table, results-screen replay and back to the results.
- [x] Look vs the Club 100 onboard frames (reference/m1a): tarmac darker and less blue, trees thinned by a third and duller. Still different from the real thing: real run-off is open airfield with few trees, wide striped kerbs, dramatic coloured sky; our sky is flat grey; the nose cam sees more kart body than the real GoPro.
- Known: frame rate numbers are noisy while other threads run Godot (balanced 25-36 fps, light 37-45, full 18-19 in a 12-kart race measured at night); the results panel shows its buttons for one frame before the table fills in; Daytona D-Max tops out near 59 mph against 70 quoted (kart_profile_test) and TeamSport petrol 39 against 45.

## Competitor-review visual gaps (2026-12-06, Sonnet; checked in screenshots against the Club 100 onboard frames)
- [x] Tyre smoke and dust (scripts/kart_fx.gd): smoke from the rear wheels on wheelspin, lock-ups and big slides; dust on gravel and grass; additive haze because alpha blending left a black halo round the kart. Player only, not the AI karts. Shots: tools/fx_shots.gd. Sparks on wall hits not done.
- [x] Racing line, tyre marks and patches stronger in the tarmac shader; contrast 1.07 to 1.13 and sun energy 0.55 to 0.72 for a punchier picture closer to the footage. The sky is still the same flat HDR, so the dramatic coloured sky and a visible sun are not done.
- [x] F12 saves a screenshot at the window's resolution (a 1920x1080 window gives a 1080p still) to Pictures/KartGame. A real render-to-1080p option (any window size) and video capture are still open (the video tooling thread covers recording).
- [ ] Not done: onboard gloves, wheel and dash detail (helmet thread owns the driver model), crowds, marshals and real tree models, motion blur, speed-scaled shake beyond the existing buzz.
- Grey void on track switch: not reproduced; the world rebuilds in one frame (tools/fx_shots.gd steps 81 to 86). It may be the frame hitch while the new track builds; a short fade would hide it.

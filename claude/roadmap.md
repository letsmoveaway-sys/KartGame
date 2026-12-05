# KartGame roadmap

Standing rules: push straight to main (no PRs); keep this file current; each plan says whether Sonnet or Opus does a step; show Dan before/after screenshots after each visual pass; run tests and Godot checks (run_*.bat) ourselves.

## M1a: match onboard video (realism is Dan's top priority)
Reference frames: reference/m1a/ (laptop only, git-ignored). Game shots: run_shots.bat -> shots/ref_pov_*.png.
- [x] Onboard camera matched: pitched ~14 deg down, 0.64 m up (Sonnet)
- [x] Overcast cloud sky, lighter tarmac (Sonnet)
- [x] Grass run-off beyond kerb, tyre walls moved back 2.5 -> 6.0 m (Dan approved) (Sonnet)
- [x] Darker patchy grass, plain white concrete kerbs, tarmac repair patches (Sonnet)
- [ ] Broader kart nose with livery, driver's shoe in view: needs kart rebuilt in Blender (tools/blender/build_kart.py) (Opus). Tried moving the camera back/up instead: nose floats with a gap, so reverted; the model needs a real front fairing
- [ ] Lamp posts, tyre wall spacing/size, distant buildings (still low-poly) (Sonnet)
- [ ] FOV check against real frames (Opus if it needs a lens model)

## Physics: real values
- [ ] Clutch engagement at 4000 rpm
- [ ] Rear-only brakes
- [ ] Power curve and tyre refit
- [ ] Confirm Club 100 Junior kart weight
- [ ] Sprockets and rev limit
- [ ] Fix the 5 contact_test failures (they fail on main with lateral transfer off too, so they predate weight transfer)

## Physics: depth
- [ ] Solid axle behaviour, marbles off the line, tyre temperature and wear

## Game
- [ ] AI opponents
- [ ] Sound and wall contact polish
- [ ] GPS ghost and coaching
- [ ] Optional arcade look and VR

## Tracks
Import with the skill in .claude/skills/import-kart-track:
- [x] Kart Silverstone GP
- [ ] Whilton Mill, Glan y Gors, Warden Law, Rowrah, PFI, Three Sisters

## Known issues
- The weave spins were fixed by the speed-scaled steering flick (steer_flick_speed_k=2).
- The 5 contact_test failures are older than weight transfer and not caused by M1a.
- Autopilot/line-drive laps currently struggle on the Silverstone GP track (not caused by M1a).

# KartGame roadmap

Standing rules: push straight to main (no PRs); keep this file current; each plan says whether Sonnet or Opus does a step; show Dan before/after screenshots after each visual pass; run tests and Godot checks (run_*.bat) ourselves.

## Built
- 3D Kart Silverstone Grand Prix (OSM trace, 12 m wide, 1.37 km), driver/chase/nose cameras, lateral weight-transfer physics, tyre walls with collision, Blender kart/driver models, procedural audio.

## M1a: match onboard video (in progress, realism is Dan's top priority)
Reference frames: reference/m1a/ (laptop only, git-ignored). Game shots: run_shots.bat -> shots/ref_pov_*.png.
- [x] Onboard camera matched: pitched ~14 deg down, 0.64 m up (Sonnet)
- [x] Overcast cloud sky, lighter tarmac (Sonnet)
- [x] Grass run-off beyond kerb, tyre walls moved back 2.5 -> 6.0 m (Dan approved) (Sonnet)
- [ ] Grass tone (real is darker, patchier) and kerbs: plain white flat concrete at corners
- [ ] Tarmac patches/oil marks, lamp posts, tyre wall spacing/size, distant buildings
- [ ] Nose model: broader livery nose, driver's shoe in view
- [ ] FOV check against real frames (Opus if it needs a lens model)

## Known issues
- Weave/spin tests, contact checks (5 fail), and autopilot/line laps fail since the weight-transfer commit; same on old and new wall distance, so not caused by M1a.

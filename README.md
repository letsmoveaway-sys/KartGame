# Karting Game (sim-lite Club100 Junior kart)

Phase 1 of the build plan: a rigid-chassis kart with a simple tyre curve and a Junior Max style
power band, on a flat test circuit. Godot 4.3+, 2D top-down for now.

## Run
1. Install Godot 4.3 or newer (standard build, not .NET): https://godotengine.org/download
2. Project Manager > Import > select `project.godot` > Run (F5).
3. Controls: W/Up throttle, S/Down brake, A/D or Left/Right steer, R reset to the start line.

The HUD shows speed, rpm, front/rear slip angle, and lap times (first lap includes the standing start).

## Layout
- `scripts/kart_physics.gd`: pure simulation, no nodes. Bicycle model, 120 Hz fixed step, rear drive and brake.
- `scripts/tyre_model.gd`: the replaceable tyre module. One method, `forces()`.
- `scripts/track.gd`: track format (closed centreline, width, elevation) and nearest-point query.
- `scripts/main.gd`: input, drawing, HUD, lap timing. Glue only.
- `data/tracks/test_circuit.json`: generated flat circuit, about 800 m. Not a real track.
- `tools/sim_check.py`: Python mirror of the physics for headless sanity checks (keep in sync by hand).
- `tools/gen_test_track.py`: regenerates the test circuit.

## Status
Written and sanity-checked in Python only. **The GDScript has not been run in Godot yet**, so expect
a typo or two on first launch. Report the error text and it gets fixed.

Every physical number is a placeholder (mass, wheelbase, weight split, Junior Max torque curve,
gearing, tyre grip, drag). Real values are still to be found; see the Project's build plan.

## Known simplifications (next upgrades)
- No weight transfer (tyre interface already takes vertical load).
- No solid rear axle (no differential) effect, which matters for kart handling.
- Rear brake only, no front brakes: matches the usual junior kart layout but is unverified here.
- No marbles, rubbering-in, tyre temperature or wear.
- Elevation is stored in the track format but unused until the 3D phase.

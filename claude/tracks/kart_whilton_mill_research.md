# Whilton Mill International — direction, start/finish, width, length

## (a) Direction: OSM way order = driving direction, **clockwise on a north-up map** (high confidence)
Evidence: AHB Racing onboard https://www.youtube.com/watch?v=HTMH6BrUdiU (Senior Rotax, 46.6 s lap) has a live mini-map HUD with a red dot. The mini-map shape is the OSM loop north-up (the "P" shape: stem at the bottom, inner loop, foot at the bottom right). The dot goes: up the left leg (0-4 s) -> top-left (8 s) -> top-right (12 s) -> down the right side (16 s) -> bottom of the S/hairpin (20 s) -> inside the inner loop (24-28 s) -> down the middle straight (32-36 s) -> bottom hook (40-44 s) -> back to the left leg (48 s). That is exactly the OSM chain 1208351124 -> 1208351123 -> 244268438 -> 1208351121 -> 1208351112 -> 1208351122 -> 1208351119 -> 1208351120 -> 1208351115 -> 1208351114 -> 1208351118 -> 1208351116 -> 1208351125 -> 1208351117 -> 1208351126 -> 1208351124.
Frames: reference/kart_whilton_mill/onboard_HTMH6BrUdiU_contact_sheet.jpg and ..._minimap_every4s.png.

## (b) Start/finish line (medium confidence, +-15 m)
The HUD lap counter resets (47.5 s at t=2 s -> 5.7 s at t=8 s) at about **t = 2.3 s** into the clip. At t=0 the mini-map dot is on the left leg about 60 m above the bottom of the stem (OSM-local ~ (-55,-67)); speed rises 42 -> 60 mph over the 2.3 s, so the line is ~55 m further on: **on the Home Straight about 10-15 m before the end of way 1208351123, i.e. OSM-local ~(-56,-12)** (roughly 25 m south of the junction with 244268438). The pit lane 1208334015 re-joins the circuit at (-55,-37), ~25 m before the line. A yellow painted line is visible across the track in the 0 s, 2 s and 48 s frames (probably the pit-exit/line markings by the clubhouse).
Pit entry: pit lane way 1208334015 starts at OSM-local (16,-82) i.e. after 1208351125 and before 1208351117 (late in the lap; the pit lane runs outside the final bend and down the clubhouse side).

## (c) Width
From the Esri z19 aerial (0.183 m/px) with tools/measure_track_width.py along the loop: **median about 5.5 m asphalt** between the kerb/edge lines; sections: Home Straight ~4.8-5.8 m (a few samples fail where the OSM line is off the track), right-hand section 1208351122 5.1-6.6 m (median 5.8), Back Straight 1208351116 3.2-6.6 (median 5.3), Pit Bend side ~5-6 m. p10 2.8 / p90 6.6 m. The mask excludes painted run-off and kerb, so true width incl. kerbs is probably 6-8 m; treat **6 m +-1 m** as the working value (Whilton is known to be a fairly narrow track). Confidence: medium-low. No published figure found.

## (d) Why OSM (1048 m) is short of the published 1200 m
kartdirectory.racing lists International **1200 m / 12 corners**, National 960 m / 13, Mill circuit 450 m / 7; whiltonmill.co.uk says 1200 m International; KartSim says 1.19 km. But the onboard lap is **46.6 s at 31-64 mph (mean of 2 s HUD samples 49 mph = 22 m/s) -> ~1020-1050 m**, matching OSM (1048 m) and not 1200 m. I conclude the **published 1200 m is nominal/rounded marketing (or counted along an outer line)**; the real centreline is ~1050 m. (KartSim's outline also fits OSM to 0.35 m with no missing sections; see SOURCES.md.)
- Corner count: kartdirectory says 12, KartSim 14.

## (e) Surface, kerbs, barriers
Frames show red/white kerbs at the corner exits (16-18 s, 52 s frames), tyre walls, grass run-off, a rough low-grip asphalt (Niki Richardson: "lack of surface grip"), a bridge-less layout. DJI aerial (Nov 2025) shows the clubhouse (red/grey building) beside the pit straight with a gantry across the track. Old concrete "Mill circuit" in the foreground of the aerial is a separate 450 m junior track.

# PFI (Lincolnshire) kart circuit: research

Data: `data/osm/kart_pfi.osm` (centre 53.0385, -0.6610), `data/lidar/kart_pfi.tif` (EA DTM 1 m, flown 2019-12), EA DSM last-return 1 m (same area, fetched for this note, not committed), Esri z19 aerial (measurement only, not committed), two YouTube onboards (frames in `reference/kart_pfi/`).

## Loop and length
Main loop = ways, in driving order: **1208588290 (Sector 3, 404 m) -> 1208588289 (Sector 1, 348 m) -> 517085040 (Sector 1, bridge, 23 m) -> 1208588288 (Sector 1, 150 m) -> 240643724 (Sector 2, 453 m) -> back to 1208588290**. Length from nodes = **1377 m** vs published 1382 m (0.4 % short, nothing to chase). Ways 1208588281 and 1208588284 (7 nodes each) are short stubs, not part of the loop.

## Flyover (the circuit crosses over itself once)
- The deck is way **517085040** (`bridge=yes layer=1`, 2 nodes, 23 m, running W-E). It crosses over way **1208588289 at its segment 16** (nodes 16-17, about 146-164 m after that way's start). The two roads cross at about 85 degrees.
- OSM `man_made=bridge` polygon 1208588280 is roughly 24 m x 18 m around the deck (x -103..-79, y -167..-149 m from 53.0385,-0.6610).
- **Heights (EA LiDAR, ODN metres)**. The composite DTM and the DSM are identical over the deck (the DTM keeps the deck surface), so deck height cannot come from DSM minus DTM. Instead: lower track at the crossing 16.8-16.9 m (way 289 nodes 14-20, either side of the underpass), deck surface 20.3-20.55 m. **Deck is about 3.5 m above the lower track surface.** Allowing ~0.6-0.8 m of deck thickness the clear height under it is about **2.8-3.0 m** (onboard frames: the kart's helmet clears it with the camera looking up into a dark underside, consistent).
- **Ramps (profile along the upper path, distances from the end of way 1208588289 = start of the deck, s = 0):**

| Section | s from deck start | ground / deck level | slope |
|---|---|---|---|
| climb starts just after the underpass (way 289 index ~20, 172 m along it) | -176 | 16.9 m | |
| climb | -176 to -60 | 16.9 -> 20.3 m | 2.8-3 % |
| flat approach | -60 to 0 | 20.3-20.4 m | ~0 |
| deck (bridge way) | 0 to +23 | 20.4-20.55 m (slight crown) | ~0 |
| descent starts right at the deck end | +23 | 20.4 m | |
| descent | +23 to +97 | 20.4 -> 16.8 m | 4.9 % avg, ~5.5 % max |
| flat after | +97 on (way 1208588288 from 74 m in) | 16.8 m | 0 |

So the up-ramp is long and gentle (~115 m, 3.4 m), the down-ramp is shorter and steeper (~74 m, 3.6 m), and the plateau is about 80 m including the 23 m deck. Surface across the deck is fully flat, no humps. Both sides are earth embankment with a concrete deck on short abutments, per the aerial (the lower track runs through a dark underpass slot).

## Direction
- OSM `oneway=yes` follows node order for every raceway way and agrees with itself (S3 -> S1 -> bridge -> S2). The pit lane (479318583 -> covered 1208588286 -> 1208588285) also enters at 98 m along Sector 3 and leaves at 358 m, i.e. the same way.
- Onboard evidence (two clips, #41 Junior Rotax and Factory Karts Senior Max): the kart is under the concrete bridge at about 4 s and again at ~60 s (lap ~56-58 s), the long pit/Panorama building and the white grid lines at 52-54 s, so the underpass comes about 8 s after the pit building. That fits OSM direction (underpass 146 m after the start of Sector 1, which starts at the pit straight), and not the reverse (the underpass would then come about 25 s after the straight). Neither clip has a HUD map, so direction confidence is **medium-high**: OSM order and the onboard timing agree.
- Net turning of the loop in OSM order is anticlockwise as seen from above for the big infield loops but the lap is mixed (right and left corners), so "clockwise" is not a useful label. Use **OSM order**.

## Start/finish and pit
- The Panorama / Dummy Grid building (OSM 479337136) is at 313 m along the loop, Race Control 358, Grand Stand 358. The pit lane exit joins at **358 m** (node 2483650497), the entry leaves at **98 m** (node 4724411524), the covered stretch runs under the Panorama room. 
- **Start/finish: first node of way 1208588289 (start of Sector 1, loop m 404, node 2483650493), best estimate +-15 m.** Evidence: KartDirectory S/F tick on its 1382 m International (Owners) map is 8 m after that node and on the Rental/National/Original maps 384 m along Sector 3 (20 m before it) (tools/kd_register.py, fit 2.0 m / 6 m); the mapper splits Sector 3 / Sector 1 here as at Rowrah (Sector 1 starts at S/F). Pit exit joins at 358 m, pit entry at 98 m. Earlier estimate (340-358 m) superseded.
- Pit lane length 202 m (129 + 39 + 34 m).

## Width (aerial z19, 0.18 m/px, `tools/measure_track_width.py`, 237 usable samples)
Percentiles of asphalt width (kerbs and run-off excluded): p10 4.7, p25 5.4, **median 6.1**, p75 6.7, p90 7.6 m.
- Sector 3 (main straight): median 5.7 m (p25 4.8, p75 6.7; the straight is wider by the pits, up to ~7.5 m).
- Sector 1 (up to the bridge): median 6.1 m. Deck 6.2-6.7 m.
- Sector 1 after the bridge: median 6.1 m.
- Sector 2: median 6.3 m (p75 6.8).
Recommend **6.0 m default, 5-8 m range**. Overlay `reference/kart_pfi/width_samples_on_aerial.png` (note the car-park side of the pit straight confuses samples, outliers above 12 m and below 3 m were dropped).

## Kerbs, barriers, surface
From the onboards: red/white sausage-style flat kerbs on apexes and exits of most corners (inside only, ~0.5-0.6 m); white edge lines on straights; **tyre walls** on the outside of fast bends (stacked black tyres, bolted) and **low concrete walls / Armco-style barriers** along the pit straight and the infield by the grandstand; grass run-off elsewhere; some corners have a short strip of tyre-tread matting (frame at 48 s). Surface is grey asphalt with light patching; the earlier aerial shows red-brown patches that are runoff and kerb paint, not track.

## Sources / evidence
- OSM ways above; EA LIDAR Composite DTM 1 m and DSM last-return 1 m (Environment Agency, OGL v3).
- YouTube onboards `iXa2zSIMzxM` and `OW3E-BLM4lo`; contact sheets in `reference/kart_pfi/`.
- Esri World Imagery z19 (measurement only).

## Not found
No published S/F coordinate, no photo of the deck, no published deck height. Heights above are LiDAR-derived (+-0.15 m).

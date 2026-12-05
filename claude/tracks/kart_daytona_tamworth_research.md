# Daytona Tamworth (Robey's Lane, B78 1AR): research

Sources: data/osm/kart_daytona_tamworth.osm (centre 52.62238,-1.63673 +450 m), KartDirectory layout SVGs (reference/kart_daytona_tamworth/kd_*.svg, registered with tools/kd_register.py, fit 0.6 m), DMAX onboard hot lap (YouTube oeuWLTxBeT8 "New layout" 53.8 s; contact sheet), Esri z19 aerial.

- **Layouts (KartDirectory)**: GP Circuit 1000 m / 14 corners (the "1,000 m International"), Extended Club 560 m / 9, Club 525 m / 5, Indy 500 m / 7. Daytona also lists Bambino/junior sessions (junior track), N35-ST (adult practice) and DMAX karts.
- **OSM**: two closed loops, A = way 135337248 (456 m) = **Indy**, B = way 341617188 (500 m) = **Club**, and links 341617192 (83 m, A node 8 -> B node 7) and 341617189 (36 m, B node 0 -> A node 14). Registered KD maps: Club 499 m drawn, Indy 458 m, GP 975 m, Extended Club 573 m.
- **GP circuit = A nodes 14-71 + A nodes 1-8 -> link 192 -> B nodes 7-71 -> link 189 -> back to A node 14: 970 m** (published 1000, KD map 975). Exact node slices in `data/osm/kart_daytona_tamworth_layouts.json`. The loop skips the bypass A nodes 9-13 and B nodes 1-6.
- **Start/finish**: GP and Indy share a tick 447 m along way A of 456 (9 m before the closing node), **52.6220899, -1.6400848**; Club tick 80 m along way B (52.6228010, -1.6423000). The aerial shows the white line/pit building there; the onboard is shot over exactly one lap from S/F (53.8 s).
- **Direction: OSM order, clockwise overall, high confidence.** The onboard's corner order matches the OSM corner profile from S/F: R90 (0-54 m), straight, R41, R95, R169 (kerb on the right at 18 s), L202 (kerb on the LEFT at 22-24 s), R194 (right kerb 28-30 s)... Corner list in the layouts json.
- **Width**: colour mask median 4.4 m (biased low); the aerial near the pits shows ~8 m (including the pit lane). Use **7 m (6-8.5)**; verify against the onboard.
- **Kerbs/barriers**: red/white kerbs on all apexes (continuous painted sausage kerbs, onboard 2, 8, 18, 22-24, 36, 50, 52 s), tyre barriers (black stacked tyres) on the outside of the fast bends and by the pits, grass run-off, white grid boxes in front of the pits, floodlit (lighting posts all round), asphalt grey.
- **Karts (not Club 100)**: Daytona lists adult N35-ST practice (from 35 pounds) and DMAX practice (from 75 pounds), plus Bambino (6-7 yrs, 107 cm) and cadet/junior (8+, 125 cm). The hot laps use DMAX and DMAX-GT karts (engine specs not researched yet); do not assume Club 100 specs.
- Elevation: fetch with tools/fetch_lidar.py --lat 52.6228 --lon -1.6405 (not fetched yet).

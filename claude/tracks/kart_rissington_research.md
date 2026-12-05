# Rissington (Rissington Kart Racing Club, Little Rissington airfield, GL54 2LR): research

Sources: data/osm/kart_rissington.osm (fetched at 51.8658,-1.6846: the track is on the airfield's east side, NOT at KartDirectory's village coordinate 51.8537,-1.7013), KartDirectory PNG layout thumbnails (reference/kart_rissington/kd_*.png; registered with tools/kd_register.py --png, fit 0.7 m), Club 100 hot lap onboard (YouTube 7KZYuG8Z2RI, 50 s), Esri z19 aerial.

- **Type: owner-driver club track, not hire.** The club runs Motorsport UK meetings with classes from Cadet to 250 Gearbox; bring your own kart. Club 100 has run there (Club 100 track guides, June 2025). What Oli drove most likely: a Club 100 (Cadet/Junior Rotax-style Club 100 kart) or a club-meeting Cadet/Junior kart; exact kart not verifiable from public data.
- **Layouts (KartDirectory)**: National 970 m / 11 corners, Gearbox 900 m / 7 corners. OSM has the Gearbox loop as closed way 1209543886 (866 m) plus two bypass ways: **National = loop with bypasses 1209543888 and 1209543887, 981 m** (published 970). Exact node slices in `data/osm/kart_rissington_layout.json`.
- **Club 100 uses the National layout**: the 50 s onboard fits the National corner order (R89, R98, L182, R181, R48, L89 at ~28 s ...) and speed (981 m in 50 s = 19.6 m/s).
- **Start/finish**: 3 m along way 1209543886 (its first node), lon -1.6854479, lat 51.8654277. Aerial shows the gantry and its shadow across the track at exactly this point, onboard starts/ends under the gantry (0 s and 50 s).
- **Direction: OSM order, clockwise, high confidence.**
- **Width**: aerial ~8 m at the S/F gantry, colour mask median 6.0 m (p10 3.2, p90 9.1; the mask undercounts). Use **7 m (6-8.5)**.
- **Kerbs/barriers/surface** (onboard): red/white kerbs on all apexes (rounded sausage kerbs, some on the outside of exits), orange cones at some apexes, a few single tyres/tyre stacks at corner exits, otherwise open grass run-off (it is an airfield) with trees and a hedge line on the horizon, old grey airfield asphalt (concrete-ish, patched), grid boxes after the gantry; very open, big sky, low horizon, little barrier presence.
- Elevation: LiDAR not fetched yet (airfield is flat, ~220 m asl): fetch with tools/fetch_lidar.py --lat 51.8658 --lon -1.6846 if wanted.

# Whilton Mill International (Whilton Locks, Daventry NN11 2NH)
Imported 2026-12-05 (Sonnet; layout registration and LiDAR fetch done on Dan's PC).
- Circuit: opened 1991; three tracks (Mill 450 m, National/Zulu about 860-1100 m, International 1190-1200 m, 14 corners). March 2024: new chicane in the final sector (Driven International design). Club 100 layout not confirmed: International assumed.
- Trace: 15 OSM ways, `data/osm/kart_whilton_mill.osm`, matched to the KartSim 2024 map by ICP (median residual 0.35 m), see reference/kart_whilton_mill/ (overlay image, SOURCES.md). Way order: 1208351124, 1124->1123, 244268438, 121, 112, 122, 119, 120 Ashby, 115, 114, 118, 116 Back Straight, 125, 117, 126 Pit Bend. Excluded: Zulu shortcuts 1208351113/1208334016/1208334017, pit lanes, old Mill Circuit 149913876 (441 m), quad track.
- Loop 1049 m against 1190-1200 m published (12% short). Shape matches the map everywhere, so it is likely a nominal vs measured length difference, not a missing section; unproven. Short chord ways cut gentle curves by 4-6 m.
- Direction: clockwise (OSM way order; the map has no arrow). Start/finish: GUESS, middle of Home Straight (ways 1124/1123). Both need an onboard video or photo.
- Width: ESTIMATE 8 m flat; measure from the DJI aerial in reference/kart_whilton_mill/.
- Elevation: EA LiDAR DTM 1 m, tile SP6060 flown 2018-12-04 (circuit existed, so as-built ground). Range 6.2 m, gradient-limited at 6%. `data/tracks/kart_whilton_mill.lidar2018.json`. No planning-document pass needed. Site-wide change quoted as 15 m (51gt3.com), not checked.
- AI balanced flying lap 60.3 s (no real reference lap).

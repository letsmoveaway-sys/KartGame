# Warden Law (Karting North East, Sunderland SR3 2PR)
Imported 2026-12-05 (first cut, Sonnet).
- Published: 1200 m, "14 varied turns" (kart-sim.com; its spec list also says 20). Layouts in OSM: main circuit, short link ways (alternate layouts) and a separate 350 m training circuit (not imported).
- Trace: OSM way 732433257 (closed, oneway, 83 nodes), `data/osm/kart_warden_law.osm`, origin 54.84863, -1.42328. Loop 1098 m (8.5% short of 1200: OSM cuts corners and has long straight chords).
- Direction: clockwise on the map = the OSM oneway direction. Not confirmed by video.
- Start/finish: GUESS, 40 m before the middle of the longest straight (`osm_to_track.py --start auto`).
- Width: ESTIMATE 8 m flat (typical UK club track 8-10 m). Needs measuring from aerial imagery.
- Elevation: flat, not yet fetched (Warden Law is hilly: the name is a hill). Needs Environment Agency LiDAR.
- Racing line: `data/lines/kart_warden_law.line.json`. AI balanced flying lap 64.1 s (no real reference lap yet).
- Walls: default tyre walls. Not checked against photos.

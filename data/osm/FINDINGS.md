# OSM kart circuit data (fetched 2026-12-05, 700 m radius, Overpass)

(c) OpenStreetMap contributors, ODbL. Files are Overpass JSON (`way(around)` + nodes). Overpass was flaky (502/429); several retries needed.

Kart ways = `highway=raceway` + `sport=karting`. Almost no way has a `name`/`note`, and most circuits are **split into many short open ways** (sections/turns), not one closed loop, so osm_to_track.py will need to chain them.

## kart_whilton_mill.osm — Whilton Mill (52.2766, -1.0880)
- Venue: way 1208347368 (leisure=sports_centre "Whilton Mill", sport karting;quad_biking;archery;clay_pigeon). Also quad track way 1208347369 (sport=quad_biking, ignore).
- Closed loop: **149913876 "Mill Circuit"** (88 nodes, closed, older mapping, west side ~(52.2763,-1.0901)).
- Pit lanes: 149913880 "Pit Lane", 1208334015 "Pit Lane".
- Newer section ways (all karting, open): 1208334016 "Zulu", 1208334017, 1208351112 "Christmas Corner", 1208351113 "Zulu", 1208351114, 1208351115, 1208351116 "Back Straight", 1208351117, 1208351118, 1208351119, 1208351120 "Ashby", 1208351121, 1208351122, 1208351123 "Home Straight", 1208351124 "Home Straight", 1208351125, 1208351126 "Pit Bend", plus 244268438 (34 nodes, unnamed).
- Odd: **two overlapping mappings** (old closed Mill Circuit vs newer 12083xxxxx sections, which look like several layouts, e.g. two "Zulu" and two "Home Straight" ways). Needs a choice of layout; sections are open ways with gaps in names.

## kart_glan_y_gors.osm — Glan y Gors Park, Cerrigydrudion (53.0354, -3.5832)
- Venue: way 1208468258 (sports_centre "Glan Y Gors Park", sport=karting, closed 81 nodes; site boundary, not the track). Node 3234396326 also named Glan y Gors (food/FHRS).
- Karting raceway ways: 1243485271 (29 nodes, open, the main track line), 1243485272 (3), 1243485273 (2), 1243485274 (2). No names.
- Odd: five `highway=raceway sport=motor` ways at the same spot (317099790, 317203094-317203097, oneway) — older mapping of the same track, probably the actual circuit; the karting ones are newer/partial. Also 395745741 (motor, 53.1156,-3.4358) is elsewhere. Track looks incomplete/fragmentary.

## kart_warden_law.osm — Karting North East, Warden Law (54.8484, -1.4235)
- Venue: way 732433258 (sports_centre "Karting North East", sport karting;motor).
- **732433257**: closed loop, 83 nodes, raceway/karting, oneway (main circuit).
- Section ways: 913615011, 913615012, 913615013, 913615014, 913615015, 913615016 (all open, short, unnamed; likely link/shortcut sections for alternate layouts).
- **913615017** "350 metre training circuit" (closed, 28 nodes) — separate small circuit.
- Odd: multiple layouts (main + sections + training). Two untagged raceway ways 1067003623/1067003625 nearby (not karting).

## kart_rowrah.osm — Rowrah / Cumbria Kart Racing Club (54.5524, -3.4420)
- Venue: way 1074792711 (sports_centre "Rowrah Circuit", operator Cumbria Kart Racing Club, closed 76 nodes = site boundary); building 323653461.
- Karting raceway ways: 1002662905 (7 nodes), 1002662914 (12), 1002662917 (5), 1002662918 (6) — open, unnamed, short; the actual circuit looks **fragmentary/gappy** (only ~30 nodes total).
- Odd: four `sport=motor` ways named "Sector 1/Pit Lane/Sector 2/Sector 3" (323654152, 323656644, 323658629, 323658630) in the same area — probably the real circuit mapping (older, tagged motor, not karting).

## kart_pfi.osm — PF International (PFI), Stragglethorpe Lane, Brandon, Grantham (53.0385, -0.6610) — REFETCHED 2026-12-05
The first fetch (53.12,-0.215, Tattershall area) was the wrong place and has been overwritten. This one is centred on the PFI site (OSM helipad "PFI Kart Circuit helipad" node 12400918776, sports_centre way 240643729 "PF International", building 479337136 "Dummy Grid / Panorama Room").
- **International loop, 5 ways chained head-to-tail, closed, 1387 m (published 1382 m):** 1208588289 "Sector 1" (350 m) -> 517085040 "Sector 1" (23 m, bridge=yes layer=1, the 2011 flyover) -> 1208588288 "Sector 1" (151 m) -> 240643724 "Sector 2" (456 m) -> 1208588290 "Sector 3" (407 m) -> back to 1208588289. Node order gives the driving direction (S1 -> S2 -> S3).
- Short spurs (layout links, National layout?): 1208588284 "Sector 1" (46 m, 2483650467->2483650465, loose ends) and 1208588281 "Sector 3" (46 m, loose ends).
- Pit lane: 479318583 "Pit Lane" (130 m) + 1208588285 "Pit Lane" (34 m) + 1208588286 "Pit Lane" (40 m, covered=yes, under the Panorama Room/dummy grid).
- Site boundary: 240643729 sports_centre "PF International" (closed, 12 nodes, not a track).
- Neighbour, NOT PFI: way 240643723 "Fulbeck Kart Circuit" (sports_centre, fulbeckkartclub.co.uk) at ~53.0455,-0.6565 with Turn 1-10 ways 1208465247-1208465268, ~800 m north-east of PFI; its ways fall mostly outside the 700 m fetch.

## kart_three_sisters.osm — Three Sisters Circuit, Wigan (53.5066, -2.6331)
- Venue: way 1208383435 (sports_centre "Three Sisters Circuit", sport karting;motor).
- **No `sport=karting` raceway ways** in the area. The mapped ways are `sport=motor`: the car/bike circuit (893420087-893420104, named corners; "Full Circuit"/"Long Circuit" ways = **several layouts**; 893420102 Pit Lane, 893420103 Pit Entry) and 1208383436, 1208383437, 1208384873-1208384875 (unnamed motor ways; 1208384873-5 unpaved, likely the kart/other tracks). The area is saved anyway.
- A karting raceway way 1141334004 exists at (53.4072, -2.6193), ~11 km south — a different venue.

## Registration / aerial checks (2026-12-05)
OSM ways were overlaid on Esri World Imagery z18 and on the KartSim layout maps (tools/register_osm_map.py, tools/aerial_tiles.py).
- **Rowrah** (reference/kart_rowrah/kartsim_track_map.png): fit residual 1.03 m. The circuit is the three **sport=motor** ways 323654152 "Sector 1" (311 m) -> 323658629 "Sector 2" (385 m) -> 323658630 "Sector 3" (317 m): closed loop, **1013 m**, 98.6% of the KartSim black line is within 5 m of OSM. Pit lane = 323656644 "Pit Lane" (130 m) plus karting way 1002662914 (146 m, matches the KartSim grey pit line). The other karting ways (1002662905, 1002662917, 1002662918, 20-54 m) are stray fragments / links, not part of the loop. KartSim: 8 corners, "Layout 1". Rowrah is NOT fragmentary once the motor ways are used; no handtrace needed.
- **Glan y Gors** (reference/kart_glan_y_gors/kartsim_track_map.png): the circuit is the closed **sport=motor** way **317099790** (994 m, 78 nodes, ~13 m node spacing, so corners slightly cut). Checked on aerial imagery: it follows the asphalt well (a few metres off in tight corners). Karting ways 1243485271 (196 m), 1243485272, 1243485273, 1243485274 are infield link roads / alternative-layout pieces (visible in the aerial between the loops); motor ways 317203094-317203097 (38-168 m) are more pieces of the same infield links. KartSim: 11 corners. The automatic KartSim-to-OSM registration failed (residual 12 m) because the schematic is distorted, so I compared with the aerial instead. No handtrace needed; node spacing could be refined from the aerial.
- **Three Sisters** (reference/kart_three_sisters/): OSM matches the aerial: it maps the car/bike circuit (named corners, "Full Circuit"/"Long Circuit"/"Esses"/"Paddock Bend"/"Lucy's Valley" = variants, pit lane 893420102 + 893420103). Unnamed asphalt closed ways 1208383436/1208383437 (106/121 m) are the two skidpad circles; unpaved ways 1208384873/74/75 (236 m total) are an infield dirt loop. **I could not find a separate paved kart-only track** within 700 m in OSM or in the aerial; the venue way 1208383435 is tagged sport=karting;motor but is only the site boundary. KartSim lists three layouts (Valley 1.5 km 12 corners, Full 1.5 km, Club 1.07 km), all of the main circuit. If Club 100 North uses the main circuit's Club layout (1.07 km) that is the OSM subset around the paddock; this is unverified.

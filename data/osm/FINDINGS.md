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

## kart_pfi.osm — PF International (PFI), Lincolnshire (53.1214, -0.2150)
- Coordinates are the only karting cluster found near Tattershall/Woodhall Spa. **No name/venue tag in OSM**, so identity as PFI is from location (please verify; Fulbeck Kart Circuit is a different venue at 53.045,-0.657).
- 13 open raceway/karting ways, source=Bing, unnamed: 108449764 (13 nodes), 108449768 (64), 108449771 (2), 108450832, 108450833, 108450834, 108450835, 108450836, 108450837, 150389456, 178545275, 178545951 (25), 178545952 (29).
- Odd: chopped into 13 pieces, no closed loop, Bing-traced; low confidence. Other karting venues seen in the wider search (not fetched): Fulbeck Kart Circuit (way 240643723 centre; Sector 1/2/3, Turn 1-10, Pit Lane ways, well mapped), ELK Motorsport (way 200959042/200959044, 53.1038,-0.7672).

## kart_three_sisters.osm — Three Sisters Circuit, Wigan (53.5066, -2.6331)
- Venue: way 1208383435 (sports_centre "Three Sisters Circuit", sport karting;motor).
- **No `sport=karting` raceway ways** in the area. The mapped ways are `sport=motor`: the car/bike circuit (893420087-893420104, named corners; "Full Circuit"/"Long Circuit" ways = **several layouts**; 893420102 Pit Lane, 893420103 Pit Entry) and 1208383436, 1208383437, 1208384873-1208384875 (unnamed motor ways; 1208384873-5 unpaved, likely the kart/other tracks). The area is saved anyway.
- A karting raceway way 1141334004 exists at (53.4072, -2.6193), ~11 km south — a different venue.

# Glan-y-Gors (GYG Karting, near Corwen): research

Sources: data/osm/kart_glan_y_gors.osm, KartDirectory layout SVG (reference/kart_glan_y_gors/kd_circuit.svg, tools/kd_register.py), Club 100 onboard (YouTube vXxd0RFWfcU, contact sheet in reference/), Esri z19 aerial.

- **Circuit = closed OSM way 317099790, 994 m (motor way).** KartDirectory: Glan-y-Gors Circuit 1100 m / 13 corners. The KD map registers onto this way at **1.1 m**, and its drawn blue line measures **999 m** at the fitted scale, so the drawn layout equals the OSM way; the published 1100 m is a nominal figure (KD's own map is 1000 m). The grey cut-throughs on the KD map (other layouts) are the shorter OSM karting ways (1243485271-4, 317203094-7).
- **Start/finish: 5 m along way 317099790, i.e. at the way's first node**, lat 53.0347951, lon -3.5839722. On the aerial a white painted line crosses the track exactly there (~7 m long), next to a pole; the onboard starts under the start gantry and grid boxes at 0 s and returns to them at 50 s.
- **Direction: OSM order, confidence medium-high.** The loop is clockwise (net -360 deg). Corner order from S/F in OSM order: right 87 deg (0-78 m), a 160 m straight, right 69 deg (238 m), right 157 deg (306-406 m), left 201 deg (490-618 m) ... The onboard shows exactly this: right bend just after the gantry (2 s), a straight until ~12 s, then right-hand corners with cones on the right (16-22 s).
- **Corner list in OSM order** (m from S/F): R87 0-78, R69 238-304, R157 306-406, L201 490-618, R49 618-660, R119 662-748, R69 748-792, L63 792-838, R51 838-880, L56 880-916, R90 916-974.
- **Width**: S/F line ~7 m long on the aerial; mask median 5.4 m (p25 4.5, p75 6.6) but biased low. Use **6.5 m (5.5-8)**.
- **Kerbs/barriers**: red-white-green (Italian-flag style) painted kerbs on the apexes and a painted wall of red/white/green blocks by the start area, white edge lines throughout, orange cones, grass run-off, no tyre walls seen. Overhead start gantry with timing board at S/F, pit building with covered grandstand beyond the line.
- Elevation: data/lidar/kart_glan_y_gors.tif (Welsh Government LiDAR).

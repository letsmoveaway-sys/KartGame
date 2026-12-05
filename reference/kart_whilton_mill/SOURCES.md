# Whilton Mill reference material

| File | Source | What it is |
|---|---|---|
| kartsim_2024_track_map.png | https://www.kart-sim.com/cdn/shop/files/whilton-mill-2024-track-map-kartsim-pro-uk-software.png (page: https://www.kart-sim.com/pages/whilton-mill-karting-circuit) | KartSim Pro UK schematic of the National/International layout, "2024" version, 1.19 km, 14 corners. Black = circuit, grey = pit lane. No direction arrow, no S/F marker, no labels. (c) KartSim, reference only |
| kartsim_zulu_track_map.png | https://www.kart-sim.com/cdn/shop/files/whilton-zulu-track-map-kartsim-pro-uk.png | KartSim schematic of the shorter "Zulu" layout (page says 0.5 mi / 1.1 km, inconsistent). Reference only |
| whiltonmill_aerial_dji_20251120.jpg | https://www.whiltonmill.co.uk/wp-content/uploads/2025/12/dji_fly_20251120_122010_21_1763641801967_photo_optimized-1-scaled.jpg | Official drone photo (Nov 2025), looking across the pits/clubhouse at the asphalt circuit; old concrete Mill Circuit in the foreground. (c) Whilton Mill, reference only |
| overlay_osm_on_kartsim_map.png | derived | OSM karting ways (data/osm/kart_whilton_mill.osm) registered onto the KartSim map by ICP (similarity transform, median residual 0.35 m). Red = matches black circuit, blue = matches grey pit lane, orange = matches neither. Magenta arrows = OSM way direction |

Searched and found nothing usable: britishkartchampionships.org/?p=22987 (no images/track info), whiltonmill.co.uk pages (no circuit map, only photos; says "1200m International Circuit" and a 450m junior circuit). No satellite/aerial viewer tiles were downloaded.

## Onboard video evidence (added 2026-12-05)
| File | Source | What it is |
|---|---|---|
| onboard_HTMH6BrUdiU_contact_sheet.jpg | https://www.youtube.com/watch?v=HTMH6BrUdiU ("Rotax Kart - Whilton Mill International Circuit - 46.6s Flying Lap - 4K Onboard GoPro", AHB Racing) | Frames every 2 s of one full lap (HUD: lap timer, mph, mini-map with red position dot). (c) AHB Racing, reference only (video not stored) |
| onboard_HTMH6BrUdiU_minimap_every4s.png | same | The HUD mini-map enlarged every 4 s: the red dot travels up the left leg, along the top, down the right side, round the hairpin, back through the middle and down the stem |
| width_samples_on_aerial.png | derived: tools/measure_track_width.py on Esri World Imagery z19 (0.183 m/px) | Asphalt width samples along the OSM loop (colour = width) |

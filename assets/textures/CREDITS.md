# Texture and sky credits

All files here are CC0 (public domain) from Poly Haven (https://polyhaven.com), downloaded 2026-11-28 through the
Blender MCP asset tool. No attribution is required; this list is for the record. Textures are 1k JPG; the sky is 2k HDR.
Poly Haven names the maps Diffuse, nor_gl (OpenGL normal, what Godot expects) and Rough; Displacement was not kept.

| Files in this folder | Poly Haven asset id | Author(s) | Used for | Size (bytes) |
|---|---|---|---|---|
| tarmac_diff.jpg / tarmac_nor.jpg / tarmac_rough.jpg | `asphalt_pit_lane` (https://polyhaven.com/a/asphalt_pit_lane) | Dimitrios Savva | track tarmac and painted run-off, 2 m tile | 2,202,940 / 2,499,270 / 885,003 |
| gravel_diff.jpg / gravel_nor.jpg / gravel_rough.jpg | `sandy_gravel` (https://polyhaven.com/a/sandy_gravel) | Charlotte Baglioni | run-off gravel (tinted orange in the shader), 2.1 m tile | 1,801,902 / 2,671,535 / 826,562 |
| grass_diff.jpg / grass_nor.jpg / grass_rough.jpg | `leafy_grass` (https://polyhaven.com/a/leafy_grass) | Charlotte Baglioni | detail on the mown grass (brightness and normals only; the green comes from the shader), 2 m tile | 2,622,379 / 3,053,943 / 964,912 |
| kerb_diff.jpg / kerb_nor.jpg / kerb_rough.jpg | `concrete_floor_worn_001` (https://polyhaven.com/a/concrete_floor_worn_001) | Dimitrios Savva, Rico Cilliers | detail on the red/white kerbs and concrete strips, 3 m tile | 1,299,418 / 1,268,198 / 1,013,861 |
| sky.hdr | `qwantani_afternoon_puresky` (https://polyhaven.com/a/qwantani_afternoon_puresky) | Greg Zaal, Jarod Guest | sky; its sun direction also sets the directional light | 4,225,710 |

How they are used (scripts/track_look.gd): the diffuse maps supply brightness detail only (divided by their average,
multiplied onto the track colours), so the overall colours stay as designed. Normal and roughness maps are used as they are.
Every file is optional: delete one and the shaders fall back to procedural surfaces for that material.
If the project is ever published, OpenStreetMap data still needs "(c) OpenStreetMap contributors (ODbL)" credit.

## Sky replaced 2026-12-05 (M1a graphics pass; first tried a cloudless overcast sky, then this one with real clouds)
| sky.hdr | `farmland_overcast` (https://polyhaven.com/a/farmland_overcast) | Grzegorz Wronkowski | overcast cloud sky and lighting, matched to the onboard footage; CC0, 2k HDR | 6,529,738 |
The earlier clear-sky file (`qwantani_afternoon_puresky`) was replaced.

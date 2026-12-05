"""Builds the trackside props and exports one .glb per prop to res://assets/props/.

Run inside Blender:  exec(open(r"C:\\dev\\kartgame\\tools\\blender\\build_props.py").read())
Builds into KA_* collections in the current scene. Each prop sits at the world origin, base on the ground (z = 0).
Brand names on boards are invented; nothing here copies a real logo.
"""
import bpy, bmesh, math, sys, importlib, os, random
from mathutils import Vector, Matrix, Euler

ROOT = os.environ.get("KG_ROOT", r"C:\dev\kartgame")
sys.path.insert(0, os.path.join(ROOT, "tools", "blender"))
import kh_helpers as kh
importlib.reload(kh)

OUT = os.path.join(ROOT, "assets", "props")
os.makedirs(OUT, exist_ok=True)
rng = random.Random(11)

M = {}
M["tyre"]    = kh.mat("Barrier_Rubber", (0.03, 0.03, 0.032), rough=0.85)
M["galv"]    = kh.mat("Galvanised", (0.62, 0.64, 0.66), metal=1.0, rough=0.4)
M["paint"]   = kh.mat("Paint_Grey", (0.35, 0.36, 0.38), metal=0.6, rough=0.45)
M["lamp"]    = kh.mat("Lamp_Glow", (0.95, 0.95, 0.90), emit=(1.0, 0.97, 0.88), emit_strength=4.0)
M["black"]   = kh.mat("Prop_Black", (0.02, 0.02, 0.022), rough=0.5)
M["white"]   = kh.mat("Prop_White", (0.85, 0.85, 0.86), rough=0.5)
M["red"]     = kh.mat("Prop_Red", (0.70, 0.02, 0.02), rough=0.4)
M["redlamp"] = kh.mat("Start_Light", (0.30, 0.0, 0.0), rough=0.2, emit=(1.0, 0.05, 0.02), emit_strength=0.0)
M["orange"]  = kh.mat("Cone_Orange", (0.95, 0.25, 0.01), rough=0.5)
# Trees: one vertex-colour material; colour per face = bark or leaf tone x light/shade baked from the normal.
M["bark"]    = kh.mat("Bark_Marker", (0.16, 0.10, 0.06), rough=0.9)
M["leaf1"]   = kh.mat("Leaf_Oak_Marker", (0.09, 0.22, 0.05), rough=0.85)
M["leaf2"]   = kh.mat("Leaf_Pine_Marker", (0.04, 0.14, 0.06), rough=0.85)
M["treev"]   = kh.mat_vcol("Tree_VertexColour")
TREE_TONES = {"Bark_Marker": (0.16, 0.10, 0.06), "Leaf_Oak_Marker": (0.10, 0.24, 0.05), "Leaf_Pine_Marker": (0.045, 0.15, 0.065)}


def tree_paint(tr, seed):
    """Bake tone x (sky light from above, darker underneath, warm/cool variation per blob) into vertex colours,
    then swap all materials for the single vertex-colour material."""
    names = [s.material.name for s in tr.material_slots]
    r2 = random.Random(seed)
    jit = {}
    def fn(p, n, mi):
        base = TREE_TONES.get(names[mi], (0.5, 0.5, 0.5))
        shade = max(0.45, min(1.15, 0.72 + 0.38 * n.z + 0.03 * p.z))
        key = (round(p.x, 0), round(p.y, 0), round(p.z, 0))
        if key not in jit:
            jit[key] = r2.uniform(0.88, 1.12)
        j = jit[key] if mi > 0 or names[mi] != "Bark_Marker" else 1.0
        return tuple(min(1.0, c * shade * j) for c in base)
    kh.vcol(tr, fn)
    tr.data.materials.clear()
    tr.data.materials.append(M["treev"])
    for poly in tr.data.polygons:
        poly.material_index = 0
M["glass"]   = kh.mat("Glass_Blue", (0.10, 0.18, 0.25), metal=0.8, rough=0.06)
M["clad"]    = kh.mat("Cladding", (0.78, 0.79, 0.80), metal=0.3, rough=0.4)
M["clad2"]   = kh.mat("Cladding_Dark", (0.14, 0.15, 0.17), metal=0.4, rough=0.4)
M["accent"]  = kh.mat("Accent_Red", (0.62, 0.015, 0.02), rough=0.3)
M["concrete"]= kh.mat("Concrete", (0.55, 0.54, 0.51), rough=0.9)
M["yellow"]  = kh.mat("Flag_Yellow", (0.95, 0.75, 0.02), rough=0.6)
M["green"]   = kh.mat("Flag_Green", (0.02, 0.45, 0.10), rough=0.6)
M["blue"]    = kh.mat("Board_Blue", (0.02, 0.12, 0.45), rough=0.4)
M["teal"]    = kh.mat("Board_Teal", (0.0, 0.35, 0.32), rough=0.4)


ONLY = globals().get("ONLY_PROPS")      # e.g. ONLY_PROPS = ["tree_oak0", "tree_oak1"] re-exports just those files


def done(objs, name):
    if ONLY and name not in ONLY:
        return None
    path = kh.export_glb(objs, os.path.join(OUT, name + ".glb"))
    tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons) for o in objs)
    print("  %-14s objects=%d tris=%d" % (name, len(objs), tris))
    return path


# ------------------------------------------------------------------ 1. barrier tyre (low poly, used ~15,000 times)
C = kh.clear_coll("P_Tyre")
R, r_in, W = 0.30, 0.19, 0.20
prof = [(r_in, -0.07), (r_in + 0.02, -0.095), (R - 0.03, -0.10), (R, -0.07), (R, 0.07), (R - 0.03, 0.10), (r_in + 0.02, 0.095), (r_in, 0.07), (r_in, -0.07)]
t = kh.lathe("BarrierTyre", prof, M["tyre"], C, segs=16, axis='Z')
kh.smooth(t, 60)
t.location = (0, 0, 0.10)
kh.set_origin(t, (0, 0, 0))
done([t], "tyre_barrier")

# ------------------------------------------------------------------ 2. floodlight post (9 m)
C = kh.clear_coll("P_Lamp")
lp = []
lp.append(kh.cyl("base", 0.20, 0.30, (0, 0, 0.15), M["concrete"], C, verts=12, axis='Z'))
lp.append(kh.cyl("pole", 0.10, 9.0, (0, 0, 4.6), M["galv"], C, verts=12, axis='Z', r2=0.055))
lp.append(kh.tube("arm", [(0, 0, 8.9), (0.35, 0, 9.25), (0.9, 0, 9.35)], 0.035, M["galv"], C))
for k, y in enumerate((-0.35, 0.35)):
    lp.append(kh.rbox("head", (0.45, 0.32, 0.12), (1.05, y, 9.30), M["paint"], C, bevel=0.02, rot=(0, math.radians(-25), 0)))
    lp.append(kh.rbox("glow", (0.40, 0.27, 0.01), (1.07, y, 9.235), M["lamp"], C, bevel=0.0, rot=(0, math.radians(-25), 0)))
lp.append(kh.rbox("box", (0.18, 0.12, 0.30), (0.0, -0.12, 1.4), M["paint"], C, bevel=0.01))
done([kh.join(lp, "LampPost")], "lamp_post")

# ------------------------------------------------------------------ 3. start/finish gantry (span 12 m between legs)
C = kh.clear_coll("P_Gantry")
g = []
SPAN, H = 12.0, 4.6
for s in (1, -1):
    y = s * SPAN / 2
    g.append(kh.rbox("footing", (0.8, 0.8, 0.25), (0, y, 0.125), M["concrete"], C, bevel=0.03))
    # truss leg: 4 posts + bracing
    for dx in (-0.2, 0.2):
        for dy in (-0.2, 0.2):
            g.append(kh.tube("post", [(dx, y + dy, 0.25), (dx, y + dy, H)], 0.035, M["white"], C, smooth_path=False, bevel_res=1))
    for k in range(8):
        z0 = 0.25 + k * (H - 0.25) / 8
        z1 = z0 + (H - 0.25) / 8
        a, b = (-0.2, 0.2) if k % 2 == 0 else (0.2, -0.2)
        g.append(kh.tube("brace", [(a, y - 0.2, z0), (b, y - 0.2, z1)], 0.015, M["white"], C, smooth_path=False, bevel_res=1))
        g.append(kh.tube("brace", [(a, y + 0.2, z0), (b, y + 0.2, z1)], 0.015, M["white"], C, smooth_path=False, bevel_res=1))
# top truss beam
for dx in (-0.2, 0.2):
    for dz in (H - 0.05, H + 0.55):
        g.append(kh.tube("chord", [(dx, -SPAN / 2 - 0.2, dz), (dx, SPAN / 2 + 0.2, dz)], 0.04, M["white"], C, smooth_path=False, bevel_res=1))
for k in range(25):
    y0 = -SPAN / 2 + k * SPAN / 24
    g.append(kh.tube("web", [(-0.2, y0, H - 0.05), (-0.2, y0 + SPAN / 48, H + 0.55)], 0.015, M["white"], C, smooth_path=False, bevel_res=1))
    g.append(kh.tube("web", [(0.2, y0, H - 0.05), (0.2, y0 + SPAN / 48, H + 0.55)], 0.015, M["white"], C, smooth_path=False, bevel_res=1))
# banner (both faces) with chequered ends and lettering
g.append(kh.rbox("banner", (0.06, 7.6, 1.05), (0, 0, H + 1.25), M["red"], C, bevel=0.01))
for face, fx in ((1, 0.035), (-1, -0.035)):
    for i in range(6):
        for j in range(3):
            if (i + j) % 2 == 0:
                for side in (-1, 1):
                    yy = side * (3.8 - 0.175 - 0.35 * i) * 1.0
                    g.append(kh.rbox("chq", (0.01, 0.35, 0.35), (fx, yy, H + 0.90 + 0.35 * j), M["black"], C, bevel=0.0))
    rot = Euler((math.radians(90), 0, math.radians(90) if face > 0 else math.radians(-90)))
    g.append(kh.text_mesh("txt", "START  /  FINISH", 0.55, (fx * 1.3, 0, H + 1.25), rot, M["white"], C, extrude=0.01))
# start light pod: 5 red lights facing the grid (-X side = approaching karts see them if they drive +X)
g.append(kh.rbox("pod", (0.25, 1.9, 0.35), (-0.30, 0, H - 0.30), M["black"], C, bevel=0.03))
lights = []
for i in range(5):
    lights.append(kh.cyl("lamp%d" % i, 0.11, 0.06, (-0.44, -0.72 + 0.36 * i, H - 0.30), M["redlamp"], C, verts=16, axis='X'))
gantry = kh.join(g, "Gantry")
for i, o in enumerate(lights):
    o.name = "StartLight_%d" % i
    kh.set_origin(o, o.location)
done([gantry] + lights, "gantry")

# ------------------------------------------------------------------ 4. trees (stylised low-poly, flat shaded)
def blob(name, r, loc, m, c, sub=2, jitter=0.22):
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_icosphere(bm, subdivisions=sub, radius=r)
    for v in bm.verts:
        v.co *= 1.0 + rng.uniform(-jitter, jitter)
    bm.to_mesh(me); bm.free()
    o = kh.new_obj(name, me, c, m)
    o.location = loc
    return kh.smooth(o, 80) or o

def leaf_shade(m_base):
    pass

C = kh.clear_coll("P_Trees")
for variant in range(2):
    # Oak (B2, 2026-11-28): a full, rounded canopy of overlapping leaf blobs, and short limbs that end INSIDE the
    # leaves, so no bare branch sticks out of the crown. Bare trunk below the canopy.
    parts = []
    hgt = 7.0 + variant * 1.5
    cz = hgt * 0.74                                   # canopy centre height
    parts.append(kh.tube("trunk", [(0, 0, 0), (0.1, 0.05, hgt * 0.35), (0.0, -0.05, hgt * 0.62)], 0.28, M["bark"], C,
                         radii=[1.0, 0.7, 0.45], res=3, bevel_res=1))
    for b in range(4):
        a = b * 1.6 + variant
        tip = (math.cos(a) * 1.0, math.sin(a) * 1.0, hgt * 0.60)
        parts.append(kh.tube("branch", [(0, 0, hgt * 0.50), tip], 0.09, M["bark"], C, smooth_path=False, radii=[1.0, 0.6],
                             bevel_res=0))
        # a leaf mass around each branch tip hides the limb ends
        parts.append(blob("skirt", rng.uniform(1.5, 1.9), (math.cos(a) * 1.4, math.sin(a) * 1.4, hgt * 0.62), M["leaf1"], C))
    n_blob = 34 + variant * 6
    for k in range(n_blob):
        phi = k * 2.399963 + variant                  # golden-angle spiral over a squashed sphere
        zf = -0.45 + 1.45 * (k + 0.5) / n_blob        # -0.45 (skirt) .. 1.0 (top)
        ring = math.sqrt(max(0.0, 1.0 - zf * zf))
        parts.append(blob("leaves", rng.uniform(0.95, 1.5),
                          (math.cos(phi) * 2.4 * ring, math.sin(phi) * 2.4 * ring, cz + zf * 2.0), M["leaf1"], C))
    parts.append(blob("crown", 2.5, (0, 0, cz + 0.3), M["leaf1"], C))
    tr = kh.join(parts, "Tree_Oak%d" % variant)
    kh.smooth(tr, 85)
    tree_paint(tr, variant)
    done([tr], "tree_oak%d" % variant)

for variant in range(2):
    parts = []
    hgt = 10.0 + variant * 2.5
    parts.append(kh.cyl("trunk", 0.22, hgt * 0.3, (0, 0, hgt * 0.15), M["bark"], C, verts=7, axis='Z', r2=0.16))
    tiers = 5
    for k in range(tiers):
        f = k / (tiers - 1)
        rad = 2.6 * (1.0 - 0.75 * f) + rng.uniform(-0.15, 0.15)
        z0 = hgt * (0.18 + 0.70 * f)
        cone = kh.cyl("tier", rad, hgt * 0.30, (0, 0, z0 + hgt * 0.15), M["leaf2"], C, verts=9, axis='Z', r2=0.05)
        cone.rotation_euler = (0, 0, rng.uniform(0, 1))
        parts.append(kh.flat(cone))
    tr = kh.join(parts, "Tree_Pine%d" % variant)
    kh.flat(tr)
    tree_paint(tr, 10 + variant)
    done([tr], "tree_pine%d" % variant)

# ------------------------------------------------------------------ 5. traffic cone
C = kh.clear_coll("P_Cone")
cone = kh.lathe("Cone", [(0.0, 0.70), (0.025, 0.70), (0.13, 0.04), (0.20, 0.04), (0.20, 0.0), (0.0, 0.0)],
                [M["orange"]], C, segs=16, axis='Z')
band = kh.lathe("band", [(0.075, 0.40), (0.088, 0.25)], M["white"], C, segs=16, axis='Z')
band2 = kh.lathe("band2", [(0.041, 0.58), (0.050, 0.50)], M["white"], C, segs=16, axis='Z')
for o in (band, band2):
    o.scale = (1.02, 1.02, 1.0)
done([kh.join([cone, band, band2], "Cone")], "cone")

# ------------------------------------------------------------------ 6. advertising boards (invented brands)
C = kh.clear_coll("P_Boards")
boards = []
for idx, (txt, bg, fg) in enumerate([("APEX OIL", M["red"], M["white"]), ("GRIDLINE TYRES", M["blue"], M["yellow"]),
                                     ("KART CLUB", M["teal"], M["white"]), ("FULL THROTTLE", M["black"], M["yellow"])]):
    p = []
    p.append(kh.rbox("panel", (0.04, 3.0, 0.75), (0, 0, 0.55), bg, C, bevel=0.01))
    for y in (-1.4, 1.4):
        p.append(kh.rbox("leg", (0.05, 0.05, 0.95), (-0.06, y, 0.475), M["galv"], C, bevel=0.0))
        p.append(kh.rbox("foot", (0.45, 0.06, 0.04), (-0.12, y, 0.02), M["galv"], C, bevel=0.0))
    p.append(kh.text_mesh("txt", txt, 0.34 if len(txt) < 12 else 0.27, (0.026, 0, 0.55),
                          Euler((math.radians(90), 0, math.radians(90))), fg, C, extrude=0.006))
    p.append(kh.rbox("trim", (0.045, 3.0, 0.05), (0.0, 0, 0.93), M["white"], C, bevel=0.0))
    b = kh.join(p, "AdBoard_%d" % idx)
    b.location = (0, idx * 4.0, 0)
    boards.append(b)
path = done(boards, "ad_boards")

# ------------------------------------------------------------------ 7. marshal post with flags
C = kh.clear_coll("P_Marshal")
p = []
p.append(kh.rbox("slab", (1.8, 1.8, 0.12), (0, 0, 0.06), M["concrete"], C, bevel=0.01))
p.append(kh.rbox("hut", (1.4, 1.3, 2.1), (0, 0, 1.17), M["white"], C, bevel=0.03))
p.append(kh.rbox("roof", (1.7, 1.6, 0.10), (0, 0, 2.27), M["accent"], C, bevel=0.02, rot=(math.radians(-6), 0, 0)))
p.append(kh.rbox("window", (0.02, 0.9, 0.6), (0.705, 0, 1.55), M["glass"], C, bevel=0.0))
p.append(kh.rbox("stripe", (1.41, 1.31, 0.12), (0, 0, 0.55), M["orange"], C, bevel=0.0))
p.append(kh.text_mesh("txt", "MARSHAL", 0.18, (0.712, 0, 1.0), Euler((math.radians(90), 0, math.radians(90))), M["black"], C, extrude=0.004))
for k, (fm, y) in enumerate(((M["yellow"], -0.45), (M["green"], 0.0), (M["blue"], 0.45))):
    p.append(kh.cyl("pole", 0.015, 1.1, (0.85, y, 0.65), M["galv"], C, verts=8, axis='Z'))
    p.append(kh.shaped_box("flag", (0.01, 0.50, 0.38), (0.85, y + 0.26, 1.0), fm, C, sub=(1, 6, 1),
                           fn=lambda u: Vector((u.x + 0.6 * math.sin((u.y + 0.5) * 5.0) * (u.y + 0.5), u.y, u.z))))
done([kh.join(p, "MarshalPost")], "marshal_post")

# ------------------------------------------------------------------ 8. clubhouse (two storeys, glass front, cantilever roof)
C = kh.clear_coll("P_Club")
p = []
L, D = 46.0, 14.0
p.append(kh.rbox("plinth", (L + 1, D + 1, 0.3), (0, 0, 0.15), M["concrete"], C, bevel=0.02))
p.append(kh.rbox("ground", (L, D, 4.0), (0, 0, 2.3), M["clad2"], C, bevel=0.03))
p.append(kh.rbox("upper", (L + 2.0, D + 1.0, 4.2), (0, -0.5, 6.4), M["clad"], C, bevel=0.03))
p.append(kh.rbox("roof", (L + 6.0, D + 6.0, 0.45), (0, -2.5, 8.75), M["clad"], C, bevel=0.05))
p.append(kh.rbox("roof_edge", (L + 6.05, 0.5, 0.5), (0, -D / 2 - 5.5, 8.75), M["accent"], C, bevel=0.02))
# glass fronts facing -Y (the track side)
for k in range(12):
    x = -L / 2 + (k + 0.5) * L / 12
    p.append(kh.rbox("gl", (L / 12 - 0.25, 0.08, 3.2), (x, -D / 2 - 0.02, 2.3), M["glass"], C, bevel=0.0))
    p.append(kh.rbox("gu", (L / 12 - 0.25, 0.08, 3.2), (x, -D / 2 - 1.02, 6.3), M["glass"], C, bevel=0.0))
# balcony with railing
p.append(kh.rbox("balcony", (L + 2.0, 3.0, 0.25), (0, -D / 2 - 2.5, 4.3), M["concrete"], C, bevel=0.02))
p.append(kh.rbox("rail_glass", (L + 2.0, 0.04, 1.0), (0, -D / 2 - 3.95, 4.95), M["glass"], C, bevel=0.0))
p.append(kh.rbox("rail_top", (L + 2.0, 0.08, 0.06), (0, -D / 2 - 3.95, 5.47), M["galv"], C, bevel=0.0))
for k in range(9):
    x = -L / 2 + k * L / 8
    p.append(kh.cyl("column", 0.18, 8.5, (x, -D / 2 - 4.8, 4.45), M["white"], C, verts=10, axis='Z'))
p.append(kh.rbox("sign", (16.0, 0.3, 1.6), (0, -D / 2 - 5.85, 7.95), M["accent"], C, bevel=0.05))
p.append(kh.text_mesh("txt", "KART CENTRE", 1.15, (0, -D / 2 - 6.02, 7.95), Euler((math.radians(90), 0, 0)), M["white"], C, extrude=0.05))
done([kh.join(p, "Clubhouse")], "clubhouse")

print("PROPS OK ->", OUT)

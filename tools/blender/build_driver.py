"""Builds the seated junior driver for the kart (step A2) into the KA_Kart collection, replacing the old one.
Body: metaballs (smooth, organic blend), converted to meshes and vertex-painted with the race-suit and rib-protector
pattern. Helmet: shell with eyeport, tinted visor, chin bar, neck roll, spoiler, painted livery.
Run after build_kart.py's earlier sections, or on its own when KA_Kart already exists:
    exec(open(r"C:\\dev\\kartgame\\tools\\blender\\build_driver.py").read())
Objects (names the game uses): Driver_Torso, Helmet (hidden in the driver's-eye view), Driver_Arms, Driver_Legs,
EyePoint (empty: where the driver's-eye camera sits).
Frame: X forward, +Y left, Z up; origin = middle of the wheelbase, on the ground.
"""
import bpy, bmesh, math, sys, importlib, os
from mathutils import Vector, Matrix, Euler, Quaternion

ROOT = r"C:\dev\kartgame"
sys.path.insert(0, os.path.join(ROOT, "tools", "blender"))
import kh_helpers as kh
importlib.reload(kh)

C = kh.coll("Kart")
_old = [n for n in ("Driver_Torso", "Driver_Arms", "Driver_Legs", "Helmet", "EyePoint") if bpy.data.objects.get(n)]
_old += [o.name for o in bpy.data.objects if o.name.startswith(("Arm_", "Joint_"))]
for n in _old:
    o = bpy.data.objects.get(n)
    if o:
        d = o.data
        bpy.data.objects.remove(o, do_unlink=True)
        if d is not None and d.users == 0 and isinstance(d, bpy.types.Mesh):
            bpy.data.meshes.remove(d)

# ------------------------------------------------------------------ colours and materials
# Oli's kit (photo, 2026-11-28): black suit with red panels, red/black gloves, black boots, white helmet,
# orange mirrored visor.
SUIT   = (0.010, 0.010, 0.012)     # black
SUIT2  = (0.62, 0.015, 0.02)       # red panels
ACCENT = (0.62, 0.015, 0.02)       # red collar, cuffs
VEST   = (0.016, 0.016, 0.018)     # rib protector (black on black, mostly hidden)
GLOVE  = (0.012, 0.012, 0.014)
M_SUIT = kh.mat_livery("Livery_Suit", rough=0.85, coat=0.0)
M_VEST = kh.mat_livery("Livery_Vest", rough=0.4, coat=0.3)
M_HELM = kh.mat_livery("Livery_Helmet", rough=0.12, coat=1.0)
M_VISOR = kh.mat("Visor_Iridium", (0.95, 0.38, 0.04), metal=1.0, rough=0.08)
M_GASKET = kh.mat("Helmet_Gasket", (0.02, 0.02, 0.02), rough=0.6)
M_STEEL = kh.mat("Steel_Dark", (0.22, 0.22, 0.24), metal=1.0, rough=0.35)
M_BOOT = kh.mat_livery("Livery_Boot", rough=0.5, coat=0.2)
M_GLOVE = kh.mat_livery("Livery_Glove", rough=0.75, coat=0.0)

K = 1.0 / 0.57     # metaball radius setting per metre of visible radius (stiffness 2, threshold 0.6)


def metaball(name):
    mb = bpy.data.metaballs.new(name)
    mb.resolution = 0.011
    mb.render_resolution = 0.011
    mb.threshold = 0.6
    o = bpy.data.objects.new(name, mb)
    C.objects.link(o)
    return mb, o


def capsule(mb, a, b, r, stiff=2.0):
    a, b = Vector(a), Vector(b)
    d = b - a
    e = mb.elements.new()
    e.type = 'CAPSULE'
    e.co = (a + b) / 2
    e.size_x = d.length / 2
    e.rotation = Vector((1, 0, 0)).rotation_difference(d.normalized())
    e.radius = r * K
    e.stiffness = stiff
    return e


def ellip(mb, c, rx, ry, rz, rot=None, stiff=2.0):
    e = mb.elements.new()
    e.type = 'ELLIPSOID'
    e.co = c
    m = max(rx, ry, rz)
    e.radius = m * K
    e.size_x, e.size_y, e.size_z = rx / m, ry / m, rz / m
    if rot:
        e.rotation = rot
    e.stiffness = stiff
    return e


def ball(mb, c, r, stiff=2.0):
    e = mb.elements.new()
    e.type = 'BALL'
    e.co = c
    e.radius = r * K
    e.stiffness = stiff
    return e


def paint_m(o, fn):
    """Per-corner vertex paint: fn(vertex_world, vertex_normal_world, material_name) -> rgb.
    Evaluating the design at each vertex (not once per face) lets the colour blend across a face, so a panel edge
    follows the true line to within one mesh cell instead of stair-stepping along face boundaries (A3)."""
    bpy.context.view_layer.update()
    me = o.data
    if "Col" in me.color_attributes:
        me.color_attributes.remove(me.color_attributes["Col"])
    ca = me.color_attributes.new("Col", 'BYTE_COLOR', 'CORNER')
    me.color_attributes.active_color = ca
    names = [m.name if m else "" for m in me.materials]
    mw = o.matrix_world
    m3 = mw.to_3x3()
    for poly in me.polygons:
        mname = names[poly.material_index] if names else ""
        for li in poly.loop_indices:
            v = me.vertices[me.loops[li].vertex_index]
            col = fn(mw @ v.co, (m3 @ v.normal).normalized(), mname)
            ca.data[li].color = (col[0], col[1], col[2], 1.0)


def soften(o, strength=0.7):
    """Smooth the per-face paint across neighbouring faces: each corner takes a blend of its own face colour and the
    average colour of every face meeting at that vertex. Hard edges between suit panels stop stair-stepping along
    the mesh and read as clean ~1 cm transitions (A3, suit edges)."""
    me = o.data
    ca = me.color_attributes["Col"]
    n = len(me.vertices)
    acc = [[0.0, 0.0, 0.0, 0] for _ in range(n)]
    for poly in me.polygons:
        li0 = poly.loop_indices[0]
        c = ca.data[li0].color
        for vi in poly.vertices:
            a = acc[vi]
            a[0] += c[0]; a[1] += c[1]; a[2] += c[2]; a[3] += 1
    for poly in me.polygons:
        for li in poly.loop_indices:
            vi = me.loops[li].vertex_index
            a = acc[vi]
            own = ca.data[li].color
            k = max(a[3], 1)
            ca.data[li].color = (own[0] + (a[0] / k - own[0]) * strength,
                                 own[1] + (a[1] / k - own[1]) * strength,
                                 own[2] + (a[2] / k - own[2]) * strength, 1.0)


def joint(name, p):
    """Empty marking a joint, read by the game's driver rig (scripts/driver_rig.gd)."""
    e = bpy.data.objects.new(name, None)
    e.empty_display_size = 0.02
    e.location = Vector(p)
    C.objects.link(e)
    return e


def bake(o, name, mat):
    """Metaball object -> mesh object (same collection), smooth shaded."""
    me = kh.evaluated_mesh(o)
    mb = o.data
    bpy.data.objects.remove(o, do_unlink=True)
    bpy.data.metaballs.remove(mb)
    me.name = name
    n = bpy.data.objects.new(name, me)
    C.objects.link(n)
    n.data.materials.append(mat)
    kh.smooth(n, 180)
    return n


# ------------------------------------------------------------------ pose (junior, about 1.60 m)
TILT = math.radians(-22)                           # torso leans back with the seat
PELVIS = Vector((-0.215, 0.0, 0.150))
UP = Vector((math.sin(-TILT) * -1, 0, math.cos(TILT)))   # torso up-axis (leans back)
UP = Vector((-math.sin(math.radians(22)), 0.0, math.cos(math.radians(22))))
def T(h, y=0.0, fwd=0.0):
    """Point on the torso: h metres up the spine from the pelvis, y to the left, fwd towards the chest."""
    f = Vector((math.cos(math.radians(22)), 0.0, math.sin(math.radians(22))))
    return PELVIS + UP * h + Vector((0, y, 0)) + f * fwd
SH_L, SH_R = T(0.39, 0.165, 0.0), T(0.39, -0.165, 0.0)
NECK0, NECK1 = T(0.42), T(0.50, 0, 0.02)
HC = Vector((-0.312, 0.0, 0.735))                  # helmet centre: head held upright, eyes forward

# hands on the steering-wheel rim (wheel centre and tilt from build_kart.py)
SW_C = Vector((0.155, 0.0, 0.455))
SW_R = Matrix.Rotation(math.radians(-44), 3, 'Y')
HAND = {s: SW_C + SW_R @ Vector((0.02, s * 0.140, 0.0)) for s in (1, -1)}

# ------------------------------------------------------------------ torso + neck (+ vest painted on)
mb, o = metaball("MbTorso")
ellip(mb, T(0.05, 0, 0.0), 0.11, 0.15, 0.09)                 # pelvis / hips
ellip(mb, T(0.17, 0, 0.0), 0.095, 0.135, 0.10)               # waist
ellip(mb, T(0.29, 0, 0.01), 0.105, 0.160, 0.11)              # chest / ribs
ellip(mb, T(0.37, 0, -0.01), 0.085, 0.175, 0.07)             # upper chest, shoulder line
ball(mb, SH_L, 0.062)
ball(mb, SH_R, 0.062)
capsule(mb, NECK0, NECK1, 0.045)
for s in (1, -1):                                             # buttocks / top of the thighs into the seat
    ball(mb, PELVIS + Vector((0.02, s * 0.085, -0.02)), 0.075)
torso = bake(o, "Driver_Torso", M_SUIT)


def suit_torso(p, n):
    # local coords along the torso
    rel = p - PELVIS
    h = rel.dot(UP)
    front = Vector((math.cos(math.radians(22)), 0, math.sin(math.radians(22))))
    fw = n.dot(front)
    ay = abs(p.y)
    if h > 0.46:                                                # neck and collar
        return ACCENT if h < 0.475 else SUIT
    if 0.15 < h < 0.40 and not (fw > 0.55 and ay < 0.075):      # rib protector over the suit, open at the front
        if 0.24 < h < 0.255 and fw > 0.2:
            return (0.25, 0.25, 0.27)                           # buckle strap
        return VEST
    if ay > 0.125 and abs(n.y) > 0.5:                          # white side panels
        return SUIT2
    return SUIT


paint_m(torso, lambda p, n, m: suit_torso(p, n))
soften(torso, 0.15)

# ------------------------------------------------------------------ arms (A5: upper arm and forearm are separate
# objects with their origin at the joint, so the game can pose them with two-bone IK against the turning wheel)
ELBOW = {}
ARM_PARTS = {}
for s, sn in ((1, "L"), (-1, "R")):
    sh = SH_L if s > 0 else SH_R
    hand = HAND[s]
    mid = (sh + hand) / 2
    elbow = mid + Vector((0.0, s * 0.10, -0.07))               # elbows out and down
    ELBOW[s] = elbow
    wrist = hand + (elbow - hand).normalized() * 0.065
    mb, o = metaball("MbArmU" + sn)
    ball(mb, sh, 0.055)
    capsule(mb, sh, elbow, 0.044)
    ball(mb, elbow, 0.042)
    up = bake(o, "Arm_%s_Upper" % sn, M_SUIT)
    mb, o = metaball("MbArmF" + sn)
    ball(mb, elbow, 0.041)
    capsule(mb, elbow, wrist, 0.037)
    fo = bake(o, "Arm_%s_Fore" % sn, M_SUIT)
    ARM_PARTS[s] = (up, fo, sh, elbow)


def suit_arm(p, n, mat=""):
    if mat == "Livery_Glove":
        return ACCENT if n.z > 0.2 else GLOVE
    s = 1 if p.y > 0 else -1
    if (p - HAND[s]).length < 0.075:
        return ACCENT                                            # suit cuff
    # white stripe on the outer/top side of each arm
    if n.z > 0.7 and abs(p.y) > 0.16:
        return SUIT2
    return SUIT



# gloves: palm block around the rim, thumb over the top, cuff. Joined into each forearm.
for s, sn in ((1, "L"), (-1, "R")):
    up, fo, sh, elbow = ARM_PARTS[s]
    hand = HAND[s]
    d = (hand - ELBOW[s]).normalized()
    q = Vector((1, 0, 0)).rotation_difference(d)
    gl = []
    g = kh.ellipsoid("glove", (0.052, 0.034, 0.042), hand, M_GLOVE, C, segs=16, rings=10)
    g.rotation_euler = q.to_euler()
    gl.append(g)
    gl.append(kh.ellipsoid("thumb", (0.03, 0.014, 0.014), hand + Vector((0.01, -s * 0.02, 0.035)), M_GLOVE, C, segs=10, rings=6))
    cuff = kh.cyl("cuff", 0.040, 0.05, (0, 0, 0), M_GLOVE, C, verts=14, axis='Z')
    cuff.rotation_euler = d.to_track_quat('Z', 'Y').to_euler()
    cuff.location = hand - d * 0.055
    gl.append(cuff)
    fo = kh.join([fo] + gl, "Arm_%s_Fore" % sn)
    paint_m(up, suit_arm)
    paint_m(fo, suit_arm)
    soften(up, 0.15)
    soften(fo, 0.15)
    kh.set_origin(up, sh)          # pivot at the shoulder
    kh.set_origin(fo, elbow)       # pivot at the elbow
    ARM_PARTS[s] = (up, fo, sh, elbow)
    joint("Joint_Shoulder_" + sn, sh)
    joint("Joint_Elbow_" + sn, elbow)
    joint("Joint_Hand_" + sn, hand)
joint("Joint_Pelvis", PELVIS)
joint("Joint_Neck", NECK0)
arms_tris = sum(len(p.vertices) - 2 for s in (1, -1) for part in ARM_PARTS[s][:2] for p in part.data.polygons)

# ------------------------------------------------------------------ legs + boots
mb, o = metaball("MbLegs")
KNEE = {}
for s in (1, -1):
    hip = PELVIS + Vector((0.03, s * 0.090, -0.005))
    knee = Vector((0.155, s * 0.150, 0.290))
    ankle = Vector((0.465, s * 0.100, 0.140))
    KNEE[s] = knee
    capsule(mb, hip, knee, 0.066)
    ball(mb, knee, 0.052)
    capsule(mb, knee, ankle, 0.046)
    ellip(mb, (hip + knee) / 2 + Vector((0, 0, 0.012)), 0.13, 0.07, 0.065,
          rot=Vector((1, 0, 0)).rotation_difference((knee - hip).normalized()))   # thigh muscle
legs = bake(o, "Driver_Legs", M_SUIT)


def suit_leg(p, n, mat=""):
    if mat == "Livery_Boot":
        return (0.62, 0.015, 0.02) if (p.z < 0.10 and abs(n.y) > 0.5) else (0.015, 0.015, 0.017)
    return SUIT2 if (abs(n.y) > 0.85 and n.y * p.y > 0 and 0.17 < p.z < 0.30) else SUIT

bt = []
for s in (1, -1):
    ankle = Vector((0.465, s * 0.100, 0.140))
    boot = kh.shaped_box("boot", (0.15, 0.072, 0.085), ankle + Vector((0.045, 0, -0.005)), M_BOOT, C,
                         fn=lambda u: Vector((u.x, u.y * (1.0 - 0.25 * max(0.0, u.x) * 2 * 0.5),
                                              u.z * (1.0 - 0.45 * max(0.0, u.x + 0.1)) - 0.12 * max(0.0, u.x) )),
                         sub=(4, 2, 2), bevel=0.0, subsurf=2, rot=(0, math.radians(-38), 0))
    bt.append(boot)
    bt.append(kh.cyl("boot_top", 0.050, 0.06, ankle + Vector((-0.012, 0, 0.03)), M_BOOT, C, verts=16, axis='Z',
                     rot=(0, math.radians(-30), 0)))
legs = kh.join([legs] + bt, "Driver_Legs")
paint_m(legs, suit_leg)
soften(legs, 0.15)

# ------------------------------------------------------------------ helmet
HR = (0.150, 0.124, 0.142)


def helmet_keep(v):
    # neck opening underneath, chin bar left in place at the front
    if v.z < -0.105:
        return False
    if v.z < -0.075 and v.x < 0.06:
        return False
    return True


shell = kh.ellipsoid("shell", HR, HC, M_HELM, C, segs=72, rings=40, keep=helmet_keep)
# lengthen the chin bar forward a little and flatten the cheeks
bm = bmesh.new(); bm.from_mesh(shell.data)
for v in bm.verts:
    if v.co.x > 0.05 and v.co.z < -0.03:
        v.co.x += 0.018 * min(1.0, (-v.co.z - 0.03) / 0.06)
    v.co.y *= 1.0 - 0.06 * max(0.0, -v.co.z / 0.14)
bm.to_mesh(shell.data); bm.free()
kh.solidify(shell, 0.006)


def eye_band(lo, hi, maxang):
    return lambda v: v.x > 0.0 and lo < v.z < hi and abs(math.atan2(v.y, v.x)) < maxang


gasket = kh.ellipsoid("gasket", (HR[0] + 0.004, HR[1] + 0.003, HR[2] + 0.002), HC, M_GASKET, C, segs=48, rings=28,
                      keep=eye_band(-0.046, 0.040, 1.18))
visor = kh.ellipsoid("visor", (HR[0] + 0.009, HR[1] + 0.007, HR[2] + 0.006), HC + Vector((0, 0, 0.002)), M_VISOR, C,
                     segs=48, rings=28, keep=eye_band(-0.040, 0.050, 1.22))
parts = [shell, gasket, visor]
for s in (1, -1):                                               # visor pivots
    parts.append(kh.cyl("pivot", 0.013, 0.008, HC + Vector((0.02, s * (HR[1] + 0.004), 0.0)), M_STEEL, C, verts=12))
neck_roll = kh.lathe("neck_roll", [(0.085, -0.004), (0.098, 0.0), (0.100, 0.012), (0.086, 0.016)], M_GASKET, C, segs=32, axis='Z')
neck_roll.location = HC + Vector((-0.01, 0, -0.112))
neck_roll.scale = (1.2, 1.0, 1.0)
parts.append(neck_roll)
helmet = kh.join(parts, "Helmet")


def helmet_paint(p, n, mat=""):
    if mat != "Livery_Helmet":
        return (0.02, 0.02, 0.02)
    return (0.85, 0.85, 0.87)                                   # plain white shell, like Oli's


paint_m(helmet, helmet_paint)

# ------------------------------------------------------------------ eye point for the driver's-eye camera
eye = bpy.data.objects.new("EyePoint", None)
eye.empty_display_size = 0.03
eye.location = HC + Vector((0.07, 0.0, 0.005))
C.objects.link(eye)

bpy.context.view_layer.update()
for o in (torso, legs, helmet):
    print("  %-14s tris=%d" % (o.name, sum(len(p.vertices) - 2 for p in o.data.polygons)))
print("  %-14s tris=%d" % ("Arm_*", arms_tris))
print("DRIVER OK")

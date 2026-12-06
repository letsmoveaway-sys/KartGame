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

ROOT = os.environ.get("KG_ROOT", r"C:\dev\kartgame")
sys.path.insert(0, os.path.join(ROOT, "tools", "blender"))
import kh_helpers as kh
importlib.reload(kh)

C = kh.coll("Kart")
_old = [n for n in ("Driver_Torso", "Driver_Arms", "Driver_Legs", "Leg_L", "Leg_R", "Helmet", "EyePoint") if bpy.data.objects.get(n)]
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
M_VISOR = kh.mat("Visor_Iridium", (0.10, 0.22, 0.45), metal=0.0, rough=0.04)
_vb = M_VISOR.node_tree.nodes.get("Principled BSDF")
_vb.inputs["Alpha"].default_value = 0.32                       # clear shield with a light blue tint, dark interior behind
try:
    M_VISOR.surface_render_method = 'BLENDED'
except Exception:
    pass
try:
    M_VISOR.blend_method = 'BLEND'
except Exception:
    pass
M_GASKET = kh.mat("Helmet_Gasket", (0.02, 0.02, 0.02), rough=0.6)
M_STEEL = kh.mat("Steel_Dark", (0.22, 0.22, 0.24), metal=1.0, rough=0.35)
M_BOOT = kh.mat_livery("Livery_Boot", rough=0.5, coat=0.2)
M_GLOVE = kh.mat_livery("Livery_Glove", rough=0.75, coat=0.0)
M_SOLE = kh.mat("Boot_Sole", (0.55, 0.55, 0.56), rough=0.7)
M_STRAP = kh.mat("Boot_Strap", (0.30, 0.30, 0.32), rough=0.6)
M_VENT = kh.mat("Helmet_Vent", (0.02, 0.02, 0.02), rough=0.35)
WHITE = (0.80, 0.80, 0.82)


def dec(o, ratio):
    """Decimate after painting: the metaball meshes are far denser than the game needs (the kart is seen from 1 m at
    the closest). Vertex colours survive the collapse."""
    md = o.modifiers.new("dec", 'DECIMATE')
    md.decimate_type = 'COLLAPSE'
    md.ratio = ratio
    kh.apply_mods(o)
    kh.smooth(o, 180)
    return o

K = 1.0 / 0.57     # metaball radius setting per metre of visible radius (stiffness 2, threshold 0.6)


def metaball(name):
    mb = bpy.data.metaballs.new(name)
    mb.resolution = 0.0135
    mb.render_resolution = 0.0135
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


def paint_m(o, fn, aa=0.008):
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
            wp = mw @ v.co
            nn = (m3 @ v.normal).normalized()
            # anti-aliased: average the design over a small cross of sample points so panel edges are smooth
            # gradients, not a staircase along the (irregular) mesh
            cols = [fn(wp, nn, mname)]
            for dv in (Vector((aa, 0, 0)), Vector((-aa, 0, 0)), Vector((0, aa, 0)), Vector((0, -aa, 0)),
                       Vector((0, 0, aa)), Vector((0, 0, -aa))):
                cols.append(fn(wp + dv, nn, mname))
            col = [sum(c[i] for c in cols) / len(cols) for i in range(3)]
            ca.data[li].color = (col[0], col[1], col[2], 1.0)



def _srgb(x):
    return 1.055 * (x ** (1 / 2.4)) - 0.055 if x > 0.0031308 else 12.92 * x


def texturise(o, fn, size, tag):
    """Replaces the vertex paint with a real texture: unwraps the object, then evaluates the design fn(world_pos,
    world_normal, material_name) for every texel (so panel edges are as crisp as the texture, whatever the mesh
    density), and swaps each Livery_* material for a textured copy named Livery_<kind>_<tag>. The game recolours that
    texture for the AI karts (red -> their colour)."""
    import numpy as np
    from mathutils import Vector
    bpy.context.view_layer.update()
    for ob in bpy.context.view_layer.objects:
        ob.select_set(False)
    bpy.context.view_layer.objects.active = o
    o.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.004)
    bpy.ops.object.mode_set(mode='OBJECT')
    me = o.data
    me.calc_loop_triangles()
    uvl = me.uv_layers.active.data
    mw = o.matrix_world
    m3 = mw.to_3x3()
    wpos = [mw @ v.co for v in me.vertices]
    wnor = [(m3 @ v.normal).normalized() for v in me.vertices]
    names = [m.name if m else "" for m in me.materials]
    img = np.zeros((size, size, 3), np.float32)
    cov = np.zeros((size, size), bool)
    for t in me.loop_triangles:
        uv = [np.array(uvl[li].uv) * size for li in t.loops]
        x0 = max(int(math.floor(min(u[0] for u in uv))) - 1, 0)
        x1 = min(int(math.ceil(max(u[0] for u in uv))) + 1, size - 1)
        y0 = max(int(math.floor(min(u[1] for u in uv))) - 1, 0)
        y1 = min(int(math.ceil(max(u[1] for u in uv))) + 1, size - 1)
        xs, ys = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        a, b, c = uv
        d = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(d) < 1e-9:
            continue
        w0 = ((b[1] - c[1]) * (xs - c[0]) + (c[0] - b[0]) * (ys - c[1])) / d
        w1 = ((c[1] - a[1]) * (xs - c[0]) + (a[0] - c[0]) * (ys - c[1])) / d
        w2 = 1.0 - w0 - w1
        eps = -0.02       # slightly generous so shared edges leave no gaps
        ins = (w0 >= eps) & (w1 >= eps) & (w2 >= eps)
        if not ins.any():
            continue
        v0, v1, v2 = t.vertices
        mname = names[me.polygons[t.polygon_index].material_index] if names else ""
        iy, ix = np.nonzero(ins)
        for yy, xx in zip(iy, ix):
            ww = (max(w0[yy, xx], 0.0), max(w1[yy, xx], 0.0), max(w2[yy, xx], 0.0))
            tot = sum(ww)
            ww = [q / tot for q in ww]
            p = wpos[v0] * ww[0] + wpos[v1] * ww[1] + wpos[v2] * ww[2]
            n = (wnor[v0] * ww[0] + wnor[v1] * ww[1] + wnor[v2] * ww[2]).normalized()
            col = fn(p, n, mname)
            img[y0 + yy, x0 + xx] = (col[0], col[1], col[2])
            cov[y0 + yy, x0 + xx] = True
    for _ in range(4):                                         # pad outwards so mip-maps and seams stay clean
        for sh, ax in ((1, 0), (-1, 0), (1, 1), (-1, 1)):
            nc = np.roll(cov, sh, ax)
            ni = np.roll(img, sh, ax)
            fill = (~cov) & nc
            img[fill] = ni[fill]
            cov = cov | fill
    img = np.clip(img, 0.0, 1.0)
    enc = img      # the design colours were chosen as vertex colours (read raw by the game), so store them raw
    rgba = np.concatenate([enc, np.ones((size, size, 1), np.float32)], axis=2)
    im = bpy.data.images.new("tex_" + tag, size, size, alpha=False)
    im.pixels.foreach_set(rgba.ravel())
    im.update()
    import tempfile
    tmp = os.path.join(tempfile.gettempdir(), "kh_tex_%s.png" % tag)    # round-trip through a file so the export sees the pixels
    im.filepath_raw = tmp
    im.file_format = 'PNG'
    im.save()
    bpy.data.images.remove(im)
    im = bpy.data.images.load(tmp)
    im.name = "tex_" + tag
    im.colorspace_settings.name = 'sRGB'
    im.pack()
    for si, m in enumerate(list(me.materials)):
        if m is None or not m.name.startswith("Livery_") or "_" + tag in m.name:
            continue
        nm = bpy.data.materials.new("%s_%s" % (m.name, tag))
        nm.use_nodes = True
        nt = nm.node_tree
        bsdf = nt.nodes.get("Principled BSDF")
        old = m.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Roughness"].default_value = old.inputs["Roughness"].default_value
        bsdf.inputs["Coat Weight"].default_value = old.inputs["Coat Weight"].default_value
        tn = nt.nodes.new("ShaderNodeTexImage")
        tn.image = im
        nt.links.new(tn.outputs["Color"], bsdf.inputs["Base Color"])
        me.materials[si] = nm
    if "Col" in me.color_attributes:
        me.color_attributes.remove(me.color_attributes["Col"])   # no vertex colour on top of the texture
    return im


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
HC = Vector((-0.310, 0.0, 0.717))                  # helmet centre: head held upright, eyes forward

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
    up_n = n.dot(UP)
    ay = abs(p.y)
    if h > 0.46:                                                # neck and collar
        return ACCENT if h < 0.475 else SUIT
    if h > 0.36 - 0.05 * min(1.0, ay / 0.15):                               # red shoulder yoke with white piping
        return SUIT2
    if 0.15 < h < 0.40 and not (fw > 0.55 and ay < 0.075):      # rib protector over the suit, open at the front
        if 0.24 < h < 0.255 and fw > 0.2:
            return (0.25, 0.25, 0.27)                           # buckle strap
        if fw < -0.45 and 0.20 < h < 0.36 and ay < 0.085:       # white number panel on the back
            return WHITE
        return VEST
    if 0.10 < h < 0.15:                                         # red belt band with white piping
        return SUIT2
    if ay > 0.128:                          # red side panels
        return SUIT2
    return SUIT


# neck brace: a collar round the neck resting on the shoulders, with a chest block in front and a block behind
M_BRACE = kh.mat("Neck_Brace", (0.025, 0.025, 0.03), rough=0.45)
M_BRACE_R = kh.mat("Neck_Brace_Red", (0.55, 0.02, 0.02), rough=0.4)
ring = []
for k in range(25):
    a = 2 * math.pi * k / 24
    ring.append(T(0.405 - 0.022 * abs(math.sin(a)) ** 0.7, 0.108 * math.sin(a), 0.085 * math.cos(a) - 0.004))
brace = [kh.tube("brace_ring", ring, 0.019, M_BRACE, C, res=10, bevel_res=2),
         kh.tube("brace_trim", [(q[0], q[1], q[2] + 0.014) for q in ring], 0.004, M_BRACE_R, C, res=10, bevel_res=2)]
brace.append(kh.ellipsoid("brace_front", (0.030, 0.062, 0.022), T(0.385, 0, 0.088), M_BRACE, C, segs=20, rings=10,
                          rot=Euler((0, math.radians(-22), 0))))
brace.append(kh.ellipsoid("brace_back", (0.028, 0.058, 0.020), T(0.395, 0, -0.086), M_BRACE, C, segs=20, rings=10,
                          rot=Euler((0, math.radians(-22), 0))))
for s_ in (1, -1):
    brace.append(kh.ellipsoid("brace_side", (0.040, 0.030, 0.034), T(0.385, s_ * 0.112, 0.0), M_BRACE, C, segs=14, rings=8))
torso = kh.join([torso] + brace, "Driver_Torso")
texturise(torso, lambda p, n, m: suit_torso(p, n), 1024, "torso")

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
        return ACCENT if n.z > 0.55 else GLOVE                   # black glove, red stripe over the back of the hand
    s = 1 if p.y > 0 else -1
    if (p - HAND[s]).length < 0.075:
        return ACCENT                                            # suit cuff
    if n.z > 0.82:
        return SUIT2                                             # red stripe along the top of the arm
    return SUIT



# gloves: palm block around the rim, four fingers wrapped round the front of it, thumb over the top, cuff, knuckle
# guard. Joined into each forearm.
for s, sn in ((1, "L"), (-1, "R")):
    up, fo, sh, elbow = ARM_PARTS[s]
    hand = HAND[s]
    d = (hand - ELBOW[s]).normalized()
    q = Vector((1, 0, 0)).rotation_difference(d)
    gl = []
    g = kh.ellipsoid("glove", (0.050, 0.034, 0.040), hand + SW_R @ Vector((0, 0, 0.006)), M_GLOVE, C, segs=16, rings=10)
    g.rotation_euler = q.to_euler()
    gl.append(g)
    # fingers: wheel-local x runs along the rim at this point, -z is the far (front) side of the rim
    for i, fx in enumerate((-0.036, -0.012, 0.012, 0.036)):
        ln = (0.92, 1.0, 0.96, 0.82)[i]
        for seg, (oy, oz, rr) in enumerate(((0.016, 0.004, 0.0105), (0.004, -0.022, 0.0098))):
            loc = SW_C + SW_R @ Vector((0.02 + fx, s * (0.140 + oy * ln), oz))
            gl.append(kh.ellipsoid("finger", (0.0112, rr * 1.15, rr * 1.35), loc, M_GLOVE, C, segs=10, rings=6,
                                   rot=SW_R.to_euler()))
    gl.append(kh.ellipsoid("thumb", (0.030, 0.013, 0.013), hand + SW_R @ Vector((0.012, -s * 0.008, 0.026)), M_GLOVE, C,
                           segs=10, rings=6, rot=SW_R.to_euler()))
    gl.append(kh.ellipsoid("knuckle", (0.042, 0.016, 0.010), hand + SW_R @ Vector((0.0, s * 0.012, 0.030)), M_GLOVE, C,
                           segs=12, rings=6, rot=SW_R.to_euler()))
    cuff = kh.cyl("cuff", 0.043, 0.06, (0, 0, 0), M_GLOVE, C, verts=14, axis='Z')
    cuff.rotation_euler = d.to_track_quat('Z', 'Y').to_euler()
    cuff.location = hand - d * 0.055
    gl.append(cuff)
    fo = kh.join([fo] + gl, "Arm_%s_Fore" % sn)
    texturise(up, suit_arm, 512, "upper" + sn)
    texturise(fo, suit_arm, 512, "fore" + sn)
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
# One object per leg (Leg_L / Leg_R), origin at the hip, so the game can press the pedals (the right foot is the
# throttle, the left the brake) by turning each leg a few degrees about its hip.
KNEE = {}
LEG_HIP = {}
for s, sn in ((1, "L"), (-1, "R")):
    hip = PELVIS + Vector((0.03, s * 0.090, -0.005))
    knee = Vector((0.155, s * 0.150, 0.290))
    ankle = Vector((0.465, s * 0.100, 0.140))
    KNEE[s] = knee
    LEG_HIP[s] = hip
    mb, o = metaball("MbLeg" + sn)
    capsule(mb, hip, knee, 0.064)
    ball(mb, knee, 0.050)
    capsule(mb, knee, ankle, 0.044)
    ellip(mb, (hip + knee) / 2 + Vector((0, 0, 0.012)), 0.13, 0.068, 0.062,
          rot=Vector((1, 0, 0)).rotation_difference((knee - hip).normalized()))   # thigh muscle
    leg = bake(o, "Leg_" + sn, M_SUIT)
    shin = (ankle - knee).normalized()
    tilt = Euler((0, math.radians(-34), 0))
    bt = []
    # boot: tall shaft, rounded toe box, thick grey sole, velcro strap, red heel tab and top band
    bt.append(kh.cyl("shaft", 0.052, 0.17, ankle - shin * 0.025, M_BOOT, C, verts=20, axis='Z', r2=0.056,
                     rot=(0, math.radians(-30), 0)))
    bt.append(kh.ellipsoid("foot", (0.125, 0.049, 0.043), ankle + Vector((0.065, 0, -0.030)), M_BOOT, C, segs=24,
                           rings=14, rot=tilt))
    bt.append(kh.ellipsoid("toe", (0.050, 0.047, 0.036), ankle + Vector((0.145, 0, -0.050)), M_BOOT, C, segs=16,
                           rings=10, rot=tilt))
    bt.append(kh.ellipsoid("sole", (0.150, 0.054, 0.011), ankle + Vector((0.078, 0, -0.064)), M_SOLE, C, segs=24,
                           rings=8, rot=tilt))
    strap = kh.ellipsoid("strap", (0.020, 0.052, 0.006), ankle + Vector((0.075, 0, 0.0)), M_STRAP, C, segs=12, rings=6,
                         rot=tilt)
    bt.append(strap)
    leg = kh.join([leg] + bt, "Leg_" + sn)
    def suit_leg(p, n, mat="", s=s):
        if mat == "Livery_Boot":
            if p.z > 0.205 and p.z < 0.225:
                return (0.62, 0.015, 0.02)                     # red band round the top of the boot
            if p.x < ankle.x - 0.035 and p.z < 0.2:
                return (0.62, 0.015, 0.02)                     # red heel tab
            if p.x > ankle.x + 0.13 and n.z > 0.3:
                return (0.62, 0.015, 0.02)                     # red toe cap
            return (0.07, 0.07, 0.075)
        if abs(n.y) > 0.8 and n.y * p.y > 0 and 0.15 < p.z < 0.31:
            return SUIT2                                       # red side stripe
        return SUIT
    texturise(leg, suit_leg, 512, "leg" + sn)
    kh.set_origin(leg, hip)
    joint("Joint_Hip_" + sn, hip)

# ------------------------------------------------------------------ helmet
HR = (0.146, 0.118, 0.136)


def lower_edge(x):
    """Height of the shell's lower edge at x: high at the back (neck opening), dropping to the deep chin bar in front."""
    return -0.070 - 0.050 * min(1.0, max(0.0, (x + 0.15) / 0.25))


def helmet_keep(v):
    if v.z < -0.128:
        return False
    if v.x < 0.10 and v.z < lower_edge(v.x):
        return False
    if v.x > 0.0 and abs(math.atan2(v.y, v.x)) < 1.10 and -0.038 < v.z < 0.042:
        return False                                                # the eyeport itself is open: you look through the visor
    return True


def sstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3.0 - 2.0 * t)


def shape_helmet(co):
    """Shapes the head ellipsoid like a real full-face shell, not a ball: egg profile (longer and lower at the back,
    flatter crown), widest at the ears, a jutting jaw with a narrow chin bar, a brow ridge over the visor."""
    x, y, z = co.x * 1.05, co.y, co.z
    zn = z / HR[2]
    if x < 0:
        x *= 1.15                                                   # longer at the back (egg shape)
        z -= 0.012 * min(1.0, -x / 0.14)                            # and tails off downwards
    if zn > 0:
        y *= 1.0 - 0.14 * zn * zn                                   # crown narrower and flatter
        z *= 1.0 - 0.05 * zn
    ear = max(0.0, 1.0 - abs(zn + 0.1) / 0.6)
    y *= 1.0 + 0.07 * ear                                           # widest at ear height
    if x > 0.0 and z < -0.035:
        t = min(1.0, (-z - 0.035) / 0.075)
        x += 0.075 * t                                              # jaw juts well forward, like a real chin bar
        y *= 1.0 - 0.22 * t * t                                     # chin bar narrows
        z -= 0.006 * t
    if x > 0.04 and -0.030 < z < 0.075:
        x += 0.006 * (1.0 - abs(z - 0.02) / 0.055)                  # brow ridge over the visor
    co.x, co.y, co.z = x, y, z


shell = kh.ellipsoid("shell", HR, HC, M_HELM, C, segs=76, rings=44, keep=helmet_keep)
bm = bmesh.new(); bm.from_mesh(shell.data)
for v in bm.verts:
    shape_helmet(v.co)
bm.to_mesh(shell.data); bm.free()
kh.solidify(shell, 0.006)


def eye_strip(name, radii, loc, m, lo, hi, maxang, nu=72, nv=14):
    """A strip of the (shaped) head surface laid out as a grid whose rim is exactly the eyeport outline, so its edges
    are smooth: wide wrap round the sides, lower edge sweeping down towards the nose, upper edge a touch higher at the
    front, as on a real full-face helmet."""
    me = bpy.data.meshes.new(name)
    bm_ = bmesh.new()
    rows = []
    for i in range(nu + 1):
        ang = maxang * (2.0 * i / nu - 1.0)
        f = sstep(0.0, 0.14, radii[0] * math.cos(ang))
        zl = lo + 0.030 * (1.0 - f)
        zh = hi + 0.008 * f
        col = []
        for j in range(nv + 1):
            z = zl + (zh - zl) * j / nv
            c_ = math.sqrt(max(0.0, 1.0 - (z / radii[2]) ** 2))
            co = Vector((radii[0] * math.cos(ang) * c_, radii[1] * math.sin(ang) * c_, z))
            shape_helmet(co)
            col.append(bm_.verts.new(co))
        rows.append(col)
    for i in range(nu):
        for j in range(nv):
            bm_.faces.new((rows[i][j], rows[i + 1][j], rows[i + 1][j + 1], rows[i][j + 1]))
    bm_.to_mesh(me); bm_.free()
    o = kh.new_obj(name, me, C, m)
    o.location = loc
    kh.smooth(o, 60)
    return o


gasket = eye_strip("gasket", (HR[0] + 0.007, HR[1] + 0.006, HR[2] + 0.005), HC, M_GASKET, -0.060, 0.062, 1.34)  # rubber frame
visor = eye_strip("visor", (HR[0] + 0.013, HR[1] + 0.011, HR[2] + 0.010), HC + Vector((0, 0, 0.002)), M_VISOR,
                  -0.052, 0.054, 1.24)                                                                     # tinted shield
parts = [shell, gasket, visor]
for s in (1, -1):                                               # visor pivots
    parts.append(kh.cyl("pivot", 0.024, 0.010, HC + Vector((0.025, s * (HR[1] * 1.06 + 0.002), 0.012)), M_STEEL, C, verts=20))
    parts.append(kh.cyl("pivot_knob", 0.012, 0.012, HC + Vector((0.025, s * (HR[1] * 1.06 + 0.012), 0.012)), M_VENT, C, verts=16))
    parts.append(kh.rbox("pivot_latch", (0.030, 0.008, 0.012), HC + Vector((0.052, s * (HR[1] * 1.06 + 0.004), 0.008)), M_VENT, C, bevel=0.003))
neck_roll = kh.lathe("neck_roll", [(0.085, -0.004), (0.098, 0.0), (0.100, 0.012), (0.086, 0.016)], M_GASKET, C, segs=32, axis='Z')
neck_roll.location = HC + Vector((-0.01, 0, -0.112))
neck_roll.scale = (1.2, 1.0, 1.0)
parts.append(neck_roll)
# details sat on the shaped shell (surf() finds the surface point and tilt for a direction from the head centre)
def surf(ux, uy, uz, push=0.0):
    d_ = Vector((ux, uy, uz)).normalized()
    co = Vector((d_.x * HR[0], d_.y * HR[1], d_.z * HR[2]))
    shape_helmet(co)
    n_ = Vector((d_.x / HR[0], d_.y / HR[1], d_.z / HR[2])).normalized()
    return HC + co + n_ * push, math.atan2(n_.x, n_.z)


def surf_eul(ux, uy, uz, push=0.0):
    """Like surf(), but also the full rotation that stands a part's Z axis on the surface normal."""
    d_ = Vector((ux, uy, uz)).normalized()
    pt_, _ = surf(ux, uy, uz, push)
    n_ = Vector((d_.x / HR[0], d_.y / HR[1], d_.z / HR[2])).normalized()
    return pt_, Vector((0, 0, 1)).rotation_difference(n_).to_euler()


pt, pit = surf(1.0, 0.0, -0.72, -0.002)
parts.append(kh.rbox("chin_vent", (0.008, 0.042, 0.016), pt, M_VENT, C, bevel=0.003, rot=(0, pit, 0)))
for row_dir, ys in (((0.30, 1.0), (-0.30, -0.15, 0.0, 0.15, 0.30)), ((0.62, 0.78), (-0.36, -0.24, -0.12, 0.0, 0.12, 0.24, 0.36)),
                    ((-0.05, 1.0), (-0.22, -0.11, 0.0, 0.11, 0.22))):
    for yv in ys:                                           # rows of small round vent holes: brow, crown front, crown rear
        pt, eul = surf_eul(row_dir[0], yv, row_dir[1], -0.0012)
        parts.append(kh.cyl("vent_dot", 0.0055, 0.004, pt, M_VENT, C, verts=10, axis='Z', rot=eul))
pt, pit = surf(-1.0, 0.0, 0.30, 0.0)
parts.append(kh.rbox("spoiler", (0.030, 0.070, 0.006), pt, M_VENT, C, bevel=0.003, rot=(0, pit, 0)))
for s_ in (1, -1):
    parts.append(kh.cyl("screw", 0.008, 0.008, HC + Vector((0.025, s_ * (HR[1] * 1.06 + 0.010), 0.012)), M_VENT, C, verts=8))
    pt, pit = surf(0.55, s_ * 0.80, -0.62, 0.002)
    parts.append(kh.rbox("cheek_vent", (0.026, 0.010, 0.010), pt, M_VENT, C, bevel=0.003))
helmet = kh.join(parts, "Helmet")


def helmet_paint(p, n, mat=""):
    """Glossy white shell like the reference photo, with thin red accents (centre stripe over the crown, a slim side
    swoosh sweeping up to the visor, a red line above the black trim) and black plastic round the lower edge. Edges
    are blended over about 1.5 mm so they stay clean at any viewing distance."""
    if mat != "Livery_Helmet":
        return (0.02, 0.02, 0.02)
    WH, RD, BK = (0.90, 0.90, 0.92), (0.62, 0.015, 0.02), (0.03, 0.03, 0.035)
    r = p - HC
    ay = abs(r.y)
    sm = lambda d: sstep(-0.0015, 0.0015, d)                       # 0 outside, 1 inside, soft over ~3 mm

    def mix(a_, b_, t):
        return tuple(a_[i] * (1.0 - t) + b_[i] * t for i in range(3))
    c = WH
    c = mix(c, RD, sm(0.013 - ay) * sm(r.z - 0.03))                 # centre stripe over the crown
    d = r.z - (-0.035 + 0.30 * (r.x + 0.15))                        # side swoosh
    c = mix(c, RD, sm(0.0055 - abs(d)) * sm(ay - 0.06) * sm(r.x + 0.14))
    c = mix(c, RD, sm(0.004 - abs(r.z + 0.098)))   # thin red line
    c = mix(c, BK, sm(lower_edge(r.x) + 0.022 - r.z) * sm(0.10 - r.x))   # thick black rubber base band
    c = mix(c, BK, sm(-0.106 - r.z))                                # black plastic lower edge
    for vx in (0.045, 0.075, 0.105):                                # rows of small round vent holes on the crown
        for vy in (-0.034, -0.017, 0.0, 0.017, 0.034):
            c = mix(c, BK, sm(0.0042 - math.hypot(r.x - vx + 0.03 * 0, r.y - vy)) * sm(r.z - 0.10))
    return c


texturise(helmet, helmet_paint, 2048, "helmet")

# ------------------------------------------------------------------ eye point for the driver's-eye camera
eye = bpy.data.objects.new("EyePoint", None)
eye.empty_display_size = 0.03
eye.location = HC + Vector((0.07, 0.0, 0.005))
C.objects.link(eye)

bpy.context.view_layer.update()
for o in (torso, bpy.data.objects["Leg_L"], helmet):
    print("  %-14s tris=%d" % (o.name, sum(len(p.vertices) - 2 for p in o.data.polygons)))
print("  %-14s tris=%d" % ("Arm_*", arms_tris))
print("DRIVER OK")

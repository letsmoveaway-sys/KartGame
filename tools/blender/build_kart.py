"""Builds the Club100 Junior/Senior kart (Birel N35X chassis, Rotax Junior Max, Dunlop KE1 slicks) with a seated
driver, then exports res://assets/kart.glb.  Matched to Club100's own photos (club100.co.uk, Adult Karts page):
satin-black CIK plastics with red/white diagonal-stripe graphics, black frame, silver floor tray, big black seat,
radiator and engine on the right, chrome perforated silencer angled across behind the seat.

Run inside Blender (builds into its own KA_Kart collection in the current scene; nothing else is touched):
    exec(open(r"C:\\dev\\kartgame\\tools\\blender\\build_kart.py").read())

Node names the game relies on (scripts/main3d.gd):
  Wheel_FL, Wheel_FR, Wheel_RL, Wheel_RR  origin at the hub, spin about local Y (Blender) = Godot Z
  SteeringWheel                           origin on the column, turns about its local Z (Blender) = Godot Y
  Helmet, Driver_Torso                    hidden in the driver's-eye camera
  Materials named Livery_*                take their colour from vertex colours
Frame: X forward, +Y left, Z up; origin = middle of the wheelbase, on the ground. Wheelbase 1.04 m.
"""
import bpy, bmesh, math, sys, importlib, os
from mathutils import Vector, Matrix, Euler

ROOT = os.environ.get("KG_ROOT", r"C:\dev\kartgame")
sys.path.insert(0, os.path.join(ROOT, "tools", "blender"))
import kh_helpers as kh
import kh_livery as kl
importlib.reload(kh)
importlib.reload(kl)

C = kh.clear_coll("Kart")

FX, RX = 0.52, -0.52          # axle x positions
R_F, R_R = 0.1275, 0.140      # tyre radii (10x4.50-5 front, 11x7.10-5 rear)
W_F, W_R = 0.115, 0.180       # tyre widths
TF, TR = 0.565, 0.610         # half track (hub centre y), front and rear
RIM = 0.0635                  # 5 inch rim
KART_NUMBER = "1"             # Dan's choice (2026-11-28): white on a red plate, like Oli's kart

# ------------------------------------------------------------------ materials
M = {}
# Bodywork livery is an image texture (A3): drawn by kh_livery.py into assets/textures/kart_paint.png.
ATLAS = kl.make_atlas()
_png = os.path.join(ROOT, "assets", "textures", "kart_paint.png")
kl.write_png(_png, kl.paint_atlas(ATLAS))
M["paint"]   = kl.mat_paint("Paint_Kart", kl.load_image(_png, "Kart_Paint"))
M["livery"]  = M["paint"]                                            # lofts start with it; UVs are assigned per part
M["frame"]   = kh.mat("Frame_Black", (0.025, 0.025, 0.028), metal=0.6, rough=0.38)
M["chrome"]  = kh.mat("Chrome", (0.86, 0.87, 0.90), metal=1.0, rough=0.10)
M["alu"]     = kh.mat("Alu_Cast", (0.62, 0.63, 0.65), metal=1.0, rough=0.45)
M["floor"]   = kh.mat("Floor_Alu", (0.78, 0.79, 0.80), metal=1.0, rough=0.32)
M["steel"]   = kh.mat("Steel_Dark", (0.22, 0.22, 0.24), metal=1.0, rough=0.35)
M["gunmetal"]= kh.mat("Exhaust_Gunmetal", (0.42, 0.42, 0.44), metal=1.0, rough=0.38)
M["engine"]  = kh.mat("Engine_Black", (0.03, 0.03, 0.035), metal=0.3, rough=0.45)
M["headred"] = kh.mat("Engine_Red", (0.60, 0.02, 0.02), metal=0.3, rough=0.3)
M["rad"]     = kh.mat("Radiator_Core", (0.28, 0.29, 0.31), metal=0.8, rough=0.55)
M["white"]   = kh.mat("Decal_White", (0.86, 0.86, 0.87), rough=0.3)
M["red"]     = kh.mat("Decal_Red", (0.60, 0.012, 0.018), rough=0.3)
M["black"]   = kh.mat("Plastic_Black", (0.018, 0.018, 0.02), rough=0.45)
M["pad"]     = kh.mat("Bumper_Pad", (0.035, 0.035, 0.038), rough=0.7)
M["seat"]    = kh.mat("Seat_Glass", (0.012, 0.012, 0.015), rough=0.12, coat=0.9)
M["tank"]    = kh.mat("Fuel_Tank", (0.82, 0.86, 0.90), rough=0.25)
M["rubber"]  = kh.mat("Tyre_Sidewall", (0.018, 0.018, 0.02), rough=0.82)
M["tread"]   = kh.mat("Tyre_Tread", (0.035, 0.035, 0.038), rough=0.62)
M["rim"]     = kh.mat("Rim_Alloy", (0.80, 0.81, 0.83), metal=1.0, rough=0.25)
M["hub"]     = kh.mat("Hub_Dark", (0.08, 0.08, 0.09), metal=0.9, rough=0.35)
M["suit"]    = kh.mat("Suit_Blue", (0.02, 0.10, 0.45), rough=0.8)
M["suit2"]   = kh.mat("Suit_White", (0.80, 0.80, 0.80), rough=0.8)
M["glove"]   = kh.mat("Gloves", (0.03, 0.03, 0.03), rough=0.7)
M["boot"]    = kh.mat("Boots", (0.05, 0.05, 0.06), rough=0.6)
M["helmet"]  = kh.mat("Helmet_Shell", (0.90, 0.90, 0.92), rough=0.15, coat=1.0)
M["hstripe"] = kh.mat("Helmet_Stripe", (0.85, 0.20, 0.01), rough=0.15, coat=1.0)
M["visor"]   = kh.mat("Visor", (0.01, 0.01, 0.015), metal=0.6, rough=0.05)
M["screen"]  = kh.mat("Dash_Screen", (0.02, 0.05, 0.02), rough=0.2, emit=(0.15, 0.9, 0.3), emit_strength=1.5)
M["grip"]    = kh.mat("Wheel_Grip", (0.03, 0.03, 0.035), rough=0.85)
M["chain"]   = kh.mat("Chain", (0.12, 0.12, 0.13), metal=1.0, rough=0.5)
M["disc"]    = kh.mat("Brake_Disc", (0.34, 0.23, 0.16), metal=0.8, rough=0.6)
M["caliper"] = kh.mat("Caliper", (0.10, 0.10, 0.11), metal=0.9, rough=0.3)
M["hose"]    = kh.mat("Hose_Black", (0.03, 0.03, 0.03), rough=0.6)
M["battery"] = kh.mat("Battery_Red", (0.55, 0.02, 0.02), rough=0.4)

# Livery colours (linear)
BLACK = (0.016, 0.016, 0.018)
DARK  = (0.055, 0.050, 0.055)
RED   = (0.60, 0.012, 0.018)
WHITE = (0.80, 0.80, 0.81)


def hatch(x, z, period=0.045, duty=0.38):
    """Diagonal stripe test used for the dark hatching in the red graphics."""
    f = ((x + z * 1.1) / period) % 1.0
    return f < duty


# ------------------------------------------------------------------ wheels (plain silver rims, black slicks)
def make_wheel(name, R, W, side, loc):
    h = W / 2
    prof = [
        (RIM + 0.002, -h + 0.010), (RIM + 0.015, -h + 0.002), (R - 0.030, -h - 0.002), (R - 0.012, -h + 0.004),
        (R - 0.004, -h + 0.014), (R, -h + 0.026),
        (R, h - 0.026),
        (R - 0.004, h - 0.014), (R - 0.012, h - 0.004), (R - 0.030, h + 0.002), (RIM + 0.015, h - 0.002), (RIM + 0.002, h - 0.010),
    ]
    idx = [0, 0, 0, 0, 1, 1, 1, 0, 0, 0, 0]
    parts = [kh.lathe(name + "_tyre", prof, [M["rubber"], M["tread"]], C, segs=40, mat_idx=idx)]
    rp = [(RIM + 0.004, -h + 0.004), (RIM + 0.007, -h + 0.010), (RIM - 0.001, -h + 0.014), (RIM - 0.003, h - 0.014),
          (RIM - 0.001, h - 0.010), (RIM + 0.004, h - 0.004)]
    parts.append(kh.lathe(name + "_rim", rp, M["rim"], C, segs=40))
    s = side
    fz = s * (h - 0.010)
    # Flat machined face with a shallow step, then the hub
    parts.append(kh.lathe(name + "_dish", [(RIM - 0.001, fz), (RIM - 0.010, fz - s * 0.004), (0.040, fz - s * 0.006),
                                          (0.036, fz - s * 0.014), (0.036, fz - s * 0.030)], M["rim"], C, segs=40))
    parts.append(kh.cyl(name + "_hub", 0.030, 0.05, (0, fz - s * 0.03, 0), M["hub"], C, verts=20))
    parts.append(kh.cyl(name + "_cap", 0.016, 0.012, (0, fz + s * 0.001, 0), M["steel"], C, verts=6))
    for k in range(3):
        a = 2 * math.pi * k / 3 + 0.5
        parts.append(kh.cyl(name + "_nut%d" % k, 0.0055, 0.010, (0.028 * math.cos(a), fz + s * 0.001, 0.028 * math.sin(a)),
                            M["steel"], C, verts=6))
    va = 2.4                                                         # tyre valve with a black cap (A4)
    parts.append(kh.cyl(name + "_valve", 0.0045, 0.022, (0.047 * math.cos(va), fz + s * 0.012, 0.047 * math.sin(va)),
                        M["chain"], C, verts=8))
    parts.append(kh.cyl(name + "_valvecap", 0.0058, 0.008, (0.047 * math.cos(va), fz + s * 0.026, 0.047 * math.sin(va)),
                        M["black"], C, verts=8))
    w = kh.join(parts, name)
    w.location = loc
    return w


wheels = [
    make_wheel("Wheel_FL", R_F, W_F, +1, (FX, TF, R_F)),
    make_wheel("Wheel_FR", R_F, W_F, -1, (FX, -TF, R_F)),
    make_wheel("Wheel_RL", R_R, W_R, +1, (RX, TR, R_R)),
    make_wheel("Wheel_RR", R_R, W_R, -1, (RX, -TR, R_R)),
]

# ------------------------------------------------------------------ chassis (black frame, chrome running gear)
T = 0.015   # 30 mm tube
ch, cr = [], []
for s in (1, -1):
    ch.append(kh.tube("rail", [(0.74, s*0.17, 0.075), (0.55, s*0.21, 0.065), (0.28, s*0.29, 0.052), (-0.05, s*0.33, 0.050),
                               (-0.36, s*0.38, 0.058), (-0.60, s*0.40, 0.070)], T, M["frame"], C))
    ch.append(kh.tube("inner", [(0.40, s*0.10, 0.052), (0.10, s*0.14, 0.048), (-0.20, s*0.18, 0.050), (-0.45, s*0.30, 0.060)],
                      0.013, M["frame"], C))
    cr.append(kh.tube("nerf", [(0.32, s*0.29, 0.055), (0.26, s*0.47, 0.075), (0.05, s*0.50, 0.08), (-0.25, s*0.50, 0.08),
                               (-0.38, s*0.40, 0.065)], 0.011, M["chrome"], C))
    cr.append(kh.tube("nose_bar", [(0.74, s*0.17, 0.075), (0.84, s*0.24, 0.085), (0.90, s*0.26, 0.09)], 0.010, M["chrome"], C))
    cr.append(kh.tube("rear_bar", [(-0.60, s*0.40, 0.070), (-0.70, s*0.50, 0.09), (-0.78, s*0.48, 0.10)], 0.010, M["chrome"], C))
    cr.append(kh.cyl("kingpin", 0.016, 0.12, (FX, s*0.30, 0.11), M["chrome"], C, verts=12, axis='Z'))
    cr.append(kh.cyl("stub", 0.011, 0.22, (FX, s*0.42, R_F), M["chrome"], C, verts=12))
    ch.append(kh.rbox("cbracket", (0.06, 0.05, 0.03), (FX, s*0.28, 0.065), M["frame"], C, bevel=0.008))
    ch.append(kh.rbox("bearing", (0.10, 0.03, 0.12), (RX, s*0.42, 0.11), M["alu"], C, bevel=0.01))
    ch.append(kh.tube("strut", [(-0.36, s*0.38, 0.06), (-0.42, s*0.26, 0.30), (-0.42, s*0.19, 0.44)], 0.008, M["chrome"], C))
for x in (0.62, 0.30, -0.22):
    hw = 0.20 if x > 0.5 else (0.29 if x > 0 else 0.35)
    ch.append(kh.tube("cross", [(x, -hw, 0.055), (x, hw, 0.055)], 0.013, M["frame"], C, smooth_path=False))
ch.append(kh.tube("front_axle_beam", [(FX, -0.30, 0.07), (FX, 0.30, 0.07)], 0.014, M["frame"], C, smooth_path=False))
cr.append(kh.cyl("rear_axle", 0.025, 1.12, (RX, 0, R_R), M["steel"], C, verts=20))
cr.append(kh.cyl("sprocket", 0.085, 0.006, (RX, -0.27, R_R), M["chain"], C, verts=40))
cr.append(kh.cyl("disc", 0.095, 0.010, (RX, 0.20, R_R), M["disc"], C, verts=40))
cr.append(kh.cyl("disc_hub", 0.045, 0.04, (RX, 0.20, R_R), M["alu"], C, verts=20))
cr.append(kh.rbox("caliper", (0.075, 0.050, 0.060), (RX + 0.085, 0.20, R_R + 0.05), M["caliper"], C, bevel=0.012, rot=(0, 0.6, 0)))
cr.append(kh.cyl("caliper_piston", 0.014, 0.012, (RX + 0.085, 0.230, R_R + 0.05), M["alu"], C, verts=12))
cr.append(kh.cyl("caliper_bleed", 0.004, 0.02, (RX + 0.105, 0.20, R_R + 0.098), M["steel"], C, verts=6, axis='Z'))
cr.append(kh.cyl("caliper_bolt1", 0.006, 0.012, (RX + 0.055, 0.236, R_R + 0.035), M["steel"], C, verts=6))
cr.append(kh.cyl("caliper_bolt2", 0.006, 0.012, (RX + 0.115, 0.236, R_R + 0.065), M["steel"], C, verts=6))
cr.append(kh.tube("column", [(0.50, 0.0, 0.10), (0.15, 0.0, 0.46)], 0.010, M["chrome"], C, smooth_path=False))
ch.append(kh.rbox("column_mount", (0.04, 0.05, 0.05), (0.33, 0.0, 0.29), M["alu"], C, bevel=0.008, rot=(0, -0.8, 0)))
for s in (1, -1):
    cr.append(kh.tube("track_rod", [(0.49, 0.0, 0.105), (0.47, s*0.30, 0.12)], 0.006, M["chrome"], C, smooth_path=False))
for y, nm in ((-0.09, "throttle"), (0.09, "brake")):          # right foot throttle (-Y is right), left foot brake
    cr.append(kh.rbox("pedal_" + nm, (0.02, 0.07, 0.10), (0.54, y, 0.13), M["alu"], C, bevel=0.005, rot=(0, -0.35, 0)))
    cr.append(kh.tube("pedal_rod", [(0.54, y, 0.07), (0.54, y, 0.12)], 0.006, M["alu"], C, smooth_path=False))

# ---- A4 detail: cables, brake line, brackets
cr.append(kh.tube("throttle_cable", [(0.54, -0.09, 0.145), (0.34, -0.19, 0.085), (0.02, -0.27, 0.09), (-0.19, -0.33, 0.17)],
                  0.0035, M["hose"], C))
cr.append(kh.cyl("cable_ferrule", 0.006, 0.014, (-0.205, -0.335, 0.18), M["alu"], C, verts=8, axis='X'))
cr.append(kh.cyl("master_cyl", 0.012, 0.075, (0.43, 0.075, 0.09), M["alu"], C, verts=12, axis='X'))
cr.append(kh.cyl("master_res", 0.015, 0.032, (0.45, 0.075, 0.135), M["black"], C, verts=12, axis='Z'))
cr.append(kh.tube("brake_line", [(0.39, 0.075, 0.09), (0.10, 0.15, 0.07), (-0.30, 0.20, 0.07), (RX + 0.09, 0.20, R_R + 0.03)],
                  0.0035, M["steel"], C))
ch.append(kh.rbox("column_clamp", (0.05, 0.06, 0.045), (0.22, 0.0, 0.385), M["alu"], C, bevel=0.01, rot=(0, -0.8, 0)))
for s in (1, -1):
    ch.append(kh.tube("panel_stay", [(0.47, s * 0.16, 0.20), (0.40, s * 0.12, 0.245), (0.34, s * 0.02, 0.29)], 0.008, M["chrome"], C))
    ch.append(kh.rbox("panel_mount", (0.03, 0.03, 0.04), (0.485, s * 0.155, 0.205), M["alu"], C, bevel=0.006))
chassis = kh.join(ch + cr, "Chassis")

# ------------------------------------------------------------------ floor tray, fuel tank, seat
floor = kh.shaped_box("Floor", (0.74, 0.50, 0.005), (0.26, 0.0, 0.038), M["floor"], C,
                      fn=lambda u: Vector((u.x, u.y * (1.0 - 0.40 * max(0.0, u.x)), u.z)), sub=(4, 2, 1), bevel=0.003)
tank = kh.shaped_box("Tank", (0.17, 0.12, 0.22), (0.20, 0.0, 0.15), M["tank"], C, bevel=0.025, segs=3)
tank_cap = kh.cyl("tank_cap", 0.024, 0.025, (0.22, 0.0, 0.272), M["black"], C, verts=16, axis='Z')
tank = kh.join([tank, tank_cap], "Tank")

seat = kh.ellipsoid("Seat", (0.25, 0.215, 0.33), (-0.28, 0.0, 0.37), M["seat"], C, segs=40, rings=22,
                    rot=(0, math.radians(-22), 0), keep=lambda v: v.x < 0.05 and v.z < 0.13)
kh.solidify(seat, 0.007)
for s in (1, -1):
    for z in (0.28, 0.42):
        b = kh.cyl("seat_bolt", 0.012, 0.012, (-0.44 + (z - 0.28) * -0.35, s * 0.207, z), M["steel"], C, verts=10)
        seat = kh.join([seat, b], "Seat")

# ------------------------------------------------------------------ bodywork (CIK plastics, vertex-painted livery)
body = []

# Side pods: tall, the top sloping down toward the kart, rounded ends. Built for the left, mirrored for the right.
def pod_section(t):
    h = 0.215 + 0.06 * t                                   # t: 0 front .. 1 rear
    return kh.rrect(-0.13, 0.13, 0.045, h, 0.04, n=5, slope=0.32, step=0.012)
POD_PATH = [(0.37, 0.535, 0.0), (0.10, 0.540, 0.0), (-0.20, 0.538, 0.0), (-0.45, 0.530, 0.0)]


def pod_paint(p, n):
    side = 1.0 if p.y > 0 else -1.0
    ay = abs(p.y)
    if n.z > 0.45:                                          # top surface
        u = (ay - 0.405) / 0.26                             # 0 inner .. 1 outer
        if 0.60 < u < 0.67:
            return WHITE
        if u > 0.22:
            if p.x > 0.02 and hatch(p.x, ay, 0.05, 0.36):
                return DARK
            return RED
        return BLACK
    if n.y * side > 0.5:                                    # outer face
        if 0.170 < p.z < 0.180:
            return WHITE
        if p.z >= 0.180:
            if p.x > 0.06 and hatch(p.x, p.z):
                return DARK
            return RED
    return BLACK


podL = kh.loft("podL", POD_PATH, pod_section, M["livery"], C, samples=90, end_round=0.12)
podR = kh.mirror_y(podL, "podR")
for o in (podL, podR):
    kl.assign_uvs(o, "pod", ATLAS, M["paint"])
body += [podL, podR]
# Bolted rubber pads low on the pods' outer faces (rear one only, as on the real kart), white band above them
for s in (1, -1):
    for xc in (-0.16,):
        body.append(kh.rbox("pad", (0.30, 0.012, 0.050), (xc, s * 0.668, 0.095), M["pad"], C, bevel=0.005))
        for dx in (-0.12, 0.0, 0.12):
            for dz in (-0.014, 0.014):
                body.append(kh.cyl("bolt", 0.0045, 0.006, (xc + dx, s * 0.675, 0.095 + dz), M["steel"], C, verts=8))
    # "birelart" lettering on the white band, "CLUB100" on the red band
    ang = (math.radians(90), 0, math.radians(180) if s > 0 else 0)
    body.append(kh.text_mesh("pod_brand", "birelart", 0.036, (0.10, s * 0.6705, 0.155), ang, M["black"], C, extrude=0.0012))
    body.append(kh.text_mesh("pod_txt", "CLUB100", 0.040, (-0.12, s * 0.6705, 0.226), ang, M["white"], C, extrude=0.0012))


# Nose: U-shaped bumper wrapping round the front wheels, tall "ears" at the ends.
def nose_section(t):
    h = 0.125 + 0.12 * (2 * t - 1) ** 4
    return kh.rrect(-0.115, 0.115, 0.04, h + 0.03, 0.04, n=5, slope=-0.45, step=0.012)
NOSE_PATH = [(0.70, -0.660, 0), (0.86, -0.610, 0), (0.930, -0.40, 0), (0.955, 0.0, 0), (0.930, 0.40, 0), (0.86, 0.610, 0),
             (0.70, 0.660, 0)]


def nose_paint(p, n):
    ay = abs(p.y)
    if n.z > 0.45:
        if 0.26 < ay < 0.285:
            return WHITE
        if ay >= 0.285:
            if hatch(ay, p.x, 0.05, 0.36) and ay < 0.45:
                return DARK
            return RED
        return BLACK
    if n.z > -0.3 and ay > 0.40 and p.z > 0.15:             # outer faces of the ears
        return RED
    return BLACK


nose = kh.loft("nose", NOSE_PATH, nose_section, M["livery"], C, samples=110, end_round=0.05)
kl.assign_uvs(nose, "nose", ATLAS, M["paint"])
body.append(nose)
for s in (1, -1):
    body.append(kh.rbox("nose_pad", (0.012, 0.24, 0.06), (0.948, s * 0.17, 0.085), M["pad"], C, bevel=0.005,
                        rot=(0, 0, s * math.radians(-12))))

# Rear bumper: full width, curving forward round the rear wheels.
def rb_section(t):
    h = 0.185 + 0.05 * (2 * t - 1) ** 2
    return kh.rrect(-0.06, 0.06, 0.05, h, 0.03, n=5, slope=0.35, step=0.012)
RB_PATH = [(-0.70, 0.745, 0), (-0.775, 0.70, 0), (-0.845, 0.47, 0), (-0.868, 0.0, 0), (-0.845, -0.47, 0), (-0.775, -0.70, 0),
           (-0.70, -0.745, 0)]


def rb_paint(p, n):
    ay = abs(p.y)
    if n.z > 0.45:
        if 0.30 < ay < 0.325:
            return WHITE
        if ay >= 0.325:
            if hatch(ay, p.x, 0.05, 0.36) and ay < 0.52:
                return DARK
            return RED
        return BLACK
    if n.x < -0.5 and p.z > 0.15 and ay > 0.33:
        return RED
    return BLACK


rb = kh.loft("rear_bumper", RB_PATH, rb_section, M["livery"], C, samples=120, end_round=0.04)
kl.assign_uvs(rb, "rear", ATLAS, M["paint"])
body.append(rb)
for s in (1, -1):
    body.append(kh.text_mesh("rb_txt", "CLUB100", 0.045, (-0.871, s * 0.50, 0.17),
                             (math.radians(90), 0, math.radians(-90)), M["white"], C, extrude=0.0012))
    body.append(kh.rbox("rb_pad", (0.012, 0.22, 0.06), (-0.862, s * 0.17, 0.10), M["pad"], C, bevel=0.005))
# Kart number on the rear bumper (red plate, white number) and on the nose top (A4)
body.append(kh.cyl("rear_plate", 0.078, 0.008, (-0.874, 0.0, 0.215), M["red"], C, verts=48, axis='X'))   # round, like the real plates
body.append(kh.text_mesh("rear_num", KART_NUMBER, 0.07, (-0.879, 0.0, 0.215),
                         (math.radians(90), 0, math.radians(-90)), M["white"], C, extrude=0.0015))
body.append(kh.text_mesh("nose_num", KART_NUMBER, 0.085, (0.955, 0.0, 0.1275),
                         (0, 0, math.radians(-90)), M["white"], C, extrude=0.0015))

# Front panel: tall black panel ahead of the driver's shins, wrapped, red graphic low down, white number plate on top.
def panel_fn(u):
    return Vector((u.x - 0.9 * (u.y * u.y) * 0.25, u.y * (1.0 - 0.22 * (0.5 - u.z)), u.z))
PANEL_TILT = math.radians(-24)
PC = Vector((0.50, 0.0, 0.30))
RT = Matrix.Rotation(PANEL_TILT, 3, 'Y')
panel = kh.shaped_box("front_panel", (0.014, 0.40, 0.32), PC, M["livery"], C, fn=panel_fn,
                      sub=(1, 24, 22), bevel=0.004, rot=(0, PANEL_TILT, 0))


def panel_paint(p, n):
    if n.x > 0.3:
        if 0.225 < p.z < 0.236:
            return WHITE
        if p.z <= 0.225 and abs(p.y) > 0.03:
            return DARK if hatch(abs(p.y), p.z, 0.04, 0.3) else RED
    return BLACK


kl.assign_uvs(panel, "panel", ATLAS, M["paint"])
body.append(panel)
plate = kh.cyl("plate", 0.088, 0.006, PC + RT @ Vector((0.009, 0, 0.075)), M["red"], C, verts=64, axis='X',
               rot=(0, PANEL_TILT, 0))   # round front number plate
body.append(plate)
FACE_FWD = RT @ Euler((math.radians(90), 0, math.radians(90))).to_matrix()
body.append(kh.text_mesh("num_front", KART_NUMBER, 0.12, PC + RT @ Vector((0.014, 0, 0.075)), FACE_FWD.to_euler(), M["white"], C,
                         extrude=0.002))
bodywork = kh.join(body, "Bodywork")

# ------------------------------------------------------------------ engine (Rotax-style, generic) on the right
en = []
EX, EY = -0.37, -0.30
en.append(kh.rbox("crankcase", (0.22, 0.15, 0.15), (EX, EY, 0.135), M["alu"], C, bevel=0.025, segs=3))
en.append(kh.cyl("cylinder", 0.055, 0.12, (EX + 0.01, EY, 0.25), M["engine"], C, verts=20, axis='Z'))
for k in range(5):
    en.append(kh.cyl("fin", 0.068, 0.006, (EX + 0.01, EY, 0.205 + 0.02 * k), M["engine"], C, verts=20, axis='Z'))
en.append(kh.rbox("head", (0.13, 0.13, 0.055), (EX + 0.01, EY, 0.335), M["headred"], C, bevel=0.018, segs=3))
en.append(kh.cyl("plug_cap", 0.013, 0.05, (EX + 0.01, EY, 0.385), M["black"], C, verts=10, axis='Z'))
en.append(kh.rbox("battery", (0.10, 0.06, 0.09), (-0.02, -0.265, 0.095), M["battery"], C, bevel=0.008))
# carb + intake silencer lying low by the pod
en.append(kh.cyl("carb", 0.028, 0.10, (EX + 0.15, EY - 0.02, 0.18), M["alu"], C, verts=14, axis='X'))
en.append(kh.cyl("carb_bowl", 0.019, 0.045, (EX + 0.15, EY - 0.02, 0.145), M["alu"], C, verts=12, axis='Z'))   # float bowl
en.append(kh.cyl("carb_top", 0.018, 0.03, (EX + 0.16, EY - 0.02, 0.215), M["black"], C, verts=12, axis='Z'))  # slide cap
en.append(kh.cyl("carb_bell", 0.034, 0.03, (EX + 0.09, EY - 0.02, 0.18), M["engine"], C, verts=14, axis='X', r2=0.026))
en.append(kh.shaped_box("airbox", (0.24, 0.11, 0.11), (0.06, -0.31, 0.115), M["engine"], C, bevel=0.035, segs=3))
en.append(kh.tube("intake", [(EX + 0.20, EY - 0.02, 0.18), (-0.08, -0.31, 0.14), (-0.06, -0.31, 0.12)], 0.025, M["engine"], C))
# radiator: vertical, beside the seat on the right, ahead of the engine; red/white side cover facing out
en.append(kh.rbox("rad_core", (0.22, 0.035, 0.29), (-0.09, -0.335, 0.30), M["rad"], C, bevel=0.004))
en.append(kh.rbox("rad_frame", (0.25, 0.045, 0.32), (-0.09, -0.335, 0.30), M["black"], C, bevel=0.01))
en.append(kh.rbox("rad_cover_w", (0.19, 0.006, 0.20), (-0.09, -0.36, 0.29), M["white"], C, bevel=0.003))
en.append(kh.rbox("rad_cover_r", (0.19, 0.007, 0.07), (-0.09, -0.361, 0.34), M["red"], C, bevel=0.002))
en.append(kh.rbox("rad_flap", (0.20, 0.008, 0.05), (-0.09, -0.312, 0.455), M["black"], C, bevel=0.003))
en.append(kh.tube("hose1", [(-0.17, -0.33, 0.43), (-0.27, -0.31, 0.42), (EX + 0.05, EY + 0.03, 0.37)], 0.012, M["hose"], C))
en.append(kh.tube("hose2", [(-0.17, -0.33, 0.18), (-0.25, -0.31, 0.12), (EX + 0.08, EY + 0.06, 0.11)], 0.012, M["hose"], C))
# exhaust: gunmetal pipe back from the cylinder, then a chrome perforated can angled across behind the seat
en.append(kh.tube("exhaust", [(EX - 0.04, EY, 0.27), (EX - 0.13, EY + 0.03, 0.31), (-0.54, -0.20, 0.37),
                              (-0.55, -0.14, 0.40)], 0.034, M["gunmetal"], C, radii=[0.6, 1.0, 1.3, 1.25]))
# Chrome can high on the right behind the seat, angled out and slightly up (as in Oli's photo) (A4)
CAN0 = Vector((-0.55, -0.13, 0.40))
CAN_DIR = Vector((-0.30, -0.92, 0.25)).normalized()
can = kh.cyl("silencer", 0.050, 0.26, (0, 0, 0), M["chrome"], C, verts=24, axis='Z')
can.rotation_euler = CAN_DIR.to_track_quat('Z', 'Y').to_euler()
can.location = CAN0 + CAN_DIR * 0.13
en.append(can)
endcap = kh.cyl("silencer_end", 0.052, 0.02, (0, 0, 0), M["chrome"], C, verts=24, axis='Z')
endcap.rotation_euler = can.rotation_euler
endcap.location = CAN0 + CAN_DIR * 0.265
en.append(endcap)
for k in range(3):   # perforations near the end
    a = k * 2.1
    side = Vector((math.cos(a) * 0.0, 0, 0))
    hole = kh.cyl("hole", 0.010, 0.02, (0, 0, 0), M["black"], C, verts=10, axis='Z')
    q = CAN_DIR.to_track_quat('Z', 'Y')
    hole.rotation_euler = (q @ Euler((math.radians(90), 0, a)).to_quaternion()).to_euler()
    radial = q @ Vector((math.cos(a), math.sin(a), 0)) * 0.046
    hole.location = CAN0 + CAN_DIR * 0.22 + radial
    en.append(hole)
for k in range(2):   # retaining springs
    en.append(kh.tube("spring", [CAN0 + CAN_DIR * 0.03 + Vector((0, 0, 0.055 + 0.01 * k)), CAN0 + CAN_DIR * 0.16 + Vector((0, 0, 0.058 + 0.01 * k))],
                      0.006, M["steel"], C, smooth_path=False))
# chain + guard
en.append(kh.tube("can_stay", [CAN0 + CAN_DIR * 0.10 + Vector((0, 0, -0.045)), (-0.42, -0.26, 0.31)], 0.007, M["steel"], C))
en.append(kh.cyl("clutch_sprocket", 0.026, 0.008, (EX - 0.05, -0.275, 0.08), M["chain"], C, verts=16))


def chain_run(p0, p1, pitch=0.0127):
    """Chain between two points in the XZ plane at y = -0.275, built from individual alternating links (A4)."""
    dx, dz = p1[0] - p0[0], p1[1] - p0[1]
    ln = math.hypot(dx, dz)
    n = max(2, int(ln / pitch))
    ang = -math.atan2(dz, dx)
    for i in range(n):
        t = (i + 0.5) / n
        wide = i % 2 == 0
        en.append(kh.rbox("link", (pitch * 0.86, 0.0075 if wide else 0.0055, 0.011 if wide else 0.009),
                          (p0[0] + dx * t, -0.275, p0[1] + dz * t), M["chain"], C, bevel=0.0008, segs=1, rot=(0, ang, 0)))


chain_run((EX - 0.05, 0.103), (RX, R_R + 0.085))
chain_run((EX - 0.05, 0.057), (RX, R_R - 0.085))
en.append(kh.rbox("chain_guard", (0.26, 0.012, 0.13), (RX + 0.06, -0.295, R_R + 0.02), M["black"], C, bevel=0.01))
engine = kh.join(en, "Engine")

# ------------------------------------------------------------------ steering wheel (round, black grip, silver spokes)
SW_C = Vector((0.155, 0.0, 0.455))
SW_TILT = math.radians(-44)
sw = []
pts = []
for k in range(33):
    a = 2 * math.pi * k / 32
    x = 0.145 * math.cos(a)
    y = 0.150 * math.sin(a)
    if x < -0.118:
        x = -0.118          # flat bottom
    pts.append((x, y, 0.0))
sw.append(kh.tube("rim", pts, 0.014, M["grip"], C, res=3))
for a in (math.radians(90), math.radians(-90), math.radians(180)):
    sw.append(kh.tube("spoke", [(0, 0, -0.02), (0.11 * math.cos(a), 0.125 * math.sin(a), 0.0)], 0.010, M["alu"], C, smooth_path=False))
sw.append(kh.cyl("boss", 0.04, 0.04, (0, 0, -0.025), M["black"], C, verts=16, axis='Z'))
sw.append(kh.rbox("dash", (0.07, 0.15, 0.02), (0.04, 0, 0.012), M["black"], C, bevel=0.006))
sw.append(kh.rbox("dash_screen", (0.045, 0.10, 0.004), (0.04, 0, 0.023), M["screen"], C, bevel=0.0))
wheel_obj = kh.join(sw, "SteeringWheel")
wheel_obj.rotation_euler = (0, SW_TILT, 0)
wheel_obj.location = SW_C

# ------------------------------------------------------------------ driver (tools/blender/build_driver.py)
exec(open(os.path.join(ROOT, "tools", "blender", "build_driver.py")).read(), {"__name__": "driverbuild"})

# ------------------------------------------------------------------ export
kart_objs = list(C.objects)
os.makedirs(os.path.join(ROOT, "assets"), exist_ok=True)
out = kh.export_glb(kart_objs, os.path.join(ROOT, "assets", "kart.glb"))
tris = 0
for o in sorted(kart_objs, key=lambda o: o.name):
    if o.type != 'MESH':
        continue
    t = sum(len(p.vertices) - 2 for p in o.data.polygons)
    tris += t
    print("  %-14s tris=%d" % (o.name, t))
print("KART OK objects=%d tris=%d -> %s" % (len(kart_objs), tris, out))

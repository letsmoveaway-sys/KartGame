"""Livery texture for the kart (step A3). Replaces the old per-face vertex paint with a real image texture.

How it works
  * The graphics are drawn analytically (numpy) at about 1 mm per texel into one atlas image. Every edge is
    anti-aliased from a signed distance, so stripes stay crisp up close and curved panels carry diagonal stripes.
  * Each bodywork part (pods, nose, rear bumper, front panel) is UV-mapped by planar projection per face class
    (top, side, front) onto its own island of the atlas, using world coordinates, so the design reads in metres.
  * The atlas is saved to assets/textures/kart_paint.png and used by the material "Paint_Kart" (glTF exports it
    embedded; the game loads it with the kart).

Design matched to Oli's Club100 photo (reference/oli_club100_kart.png): mostly white with crimson swooshes over
black plastics, thin white pinstripes, dark speed-line hatching, black bumpers and pads.
Frame: X forward, +Y left, Z up, metres.
"""
import bpy, math, os, struct, zlib
import numpy as np

ATLAS = 2048
PAD = 6
PPM = 800.0            # texels per metre; reduced automatically until every island fits

# sRGB colours (the texture is stored as sRGB)
BLACK = np.array([0.045, 0.045, 0.050])
DARK = np.array([0.22, 0.035, 0.055])      # dark maroon speed lines
RED = np.array([0.52, 0.045, 0.085])       # deep crimson: the first 0.69 crimson rendered as bright red under the overcast light, the photo is darker
WHITE = np.array([0.93, 0.93, 0.94])
GREY = np.array([0.50, 0.51, 0.53])


# ------------------------------------------------------------------ drawing helpers
def cov(d):
    """Anti-aliased coverage from a signed distance in metres (negative = inside)."""
    return np.clip(0.5 - d * PPM, 0.0, 1.0)


def over(img, col, a):
    a = a[..., None]
    return img * (1.0 - a) + np.asarray(col, dtype=np.float32) * a


def d_band(x, lo, hi):
    """Signed distance of the band lo < x < hi (negative inside)."""
    return np.maximum(lo - x, x - hi)


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def line_sd(u, v, p, q):
    """Signed distance to the infinite line p -> q, positive on its left."""
    dx, dy = q[0] - p[0], q[1] - p[1]
    L = math.hypot(dx, dy)
    return ((u - p[0]) * dy * -1.0 + (v - p[1]) * dx) / L


def stripe(u, v, p, q, w):
    """Coverage of a straight stripe of width w centred on the line p -> q."""
    return cov(np.abs(line_sd(u, v, p, q)) - w * 0.5)


def hatch_lines(u, v, dirv, pitch, width, phase=0.0):
    """Coverage of parallel lines (family of lines perpendicular to dirv), spacing `pitch`, thickness `width`."""
    L = math.hypot(*dirv)
    s = (u * dirv[0] + v * dirv[1]) / L + phase
    f = np.abs(((s / pitch) % 1.0) - 0.5) * pitch        # metres from the middle of each cell, where the line sits
    return cov(f - width * 0.5)


# ------------------------------------------------------------------ the designs: fn(U, V) -> (h, w, 3)
def pod_out(U, V):
    """Pod outer face. U = x (front is +x), V = z."""
    img = np.zeros(U.shape + (3,), np.float32) + BLACK
    img = over(img, WHITE, cov(d_band(V, 0.125, 0.185)))                 # white band above the rubber pad
    red = cov(0.197 - V)                                                 # red top band
    img = over(img, RED, red)
    img = over(img, WHITE, cov(d_band(V, 0.185, 0.197)))                 # white pinstripe between the two
    # swept front end: red right down to the floor, with a white edge line inside it
    sl = line_sd(U, V, (0.30, 0.03), (0.20, 0.34))                       # > 0 behind the edge, < 0 in front
    img = over(img, RED, cov(sl))
    img = over(img, WHITE, cov(np.abs(sl + 0.022) - 0.0045) * ss(0.045, 0.06, V))
    # diagonal white swoosh across the red band, and dark speed lines behind it
    p, q = (-0.55, 0.215), (0.12, 0.30)
    inband = cov(0.197 - V) * cov(-(V - (0.27 + 0.06 * np.clip((0.37 - U) / 0.82, 0, 1)) - 0.06))
    hat = hatch_lines(U, V, (-(q[1] - p[1]), q[0] - p[0]), 0.026, 0.0065) * ss(-0.52, -0.1, U) * (1.0 - ss(0.0, 0.2, U))
    img = over(img, DARK, hat * red * 0.75)
    img = over(img, WHITE, stripe(U, V, p, q, 0.011) * red * (1.0 - cov(sl)))
    return img


def pod_top(U, V):
    """Pod top. U = |y| - 0.40 (0 inner edge .. 0.27 outer edge), V = x."""
    img = np.zeros(U.shape + (3,), np.float32) + BLACK
    outer = cov(0.055 - U)                                               # red outboard of the black inner strip
    img = over(img, RED, outer)
    img = over(img, WHITE, cov(np.abs(U - 0.062) - 0.0035) * outer)      # thin pin along the red/black edge
    # long white stripe, curving out to the edge at the front where it tapers to a point
    uc = 0.168 + 0.10 * ss(0.05, 0.34, V)
    w = 0.019 * (1.0 - ss(0.12, 0.345, V))
    img = over(img, WHITE, cov(np.abs(U - uc) - w * 0.5) * (w > 0.0005))
    # dark diagonal speed lines in the red outboard of the stripe
    hat = hatch_lines(U, V, (1.0, 0.85), 0.040, 0.014) * ss(-0.30, 0.05, V) * cov(0.205 - U) * (1.0 - ss(0.25, 0.34, V))
    img = over(img, DARK, hat * outer * cov(uc + 0.016 - U) * 0.8)       # only outboard of the white stripe
    return img


def _wing(ay, x, x_front, k, a0, w):
    """Coverage of a swept stripe in (|y|, x): centre line ay = a0 + k * (x_front - x), width w."""
    return cov(np.abs(ay - (a0 + k * (x_front - x))) - w * 0.5)


def nose_top(U, V):
    """Nose top. U = y, V = x."""
    ay = np.abs(U)
    img = np.zeros(U.shape + (3,), np.float32) + BLACK
    outer = cov(0.285 - ay)
    img = over(img, RED, outer)
    img = over(img, WHITE, cov(d_band(ay, 0.262, 0.286)))               # white pin round the black centre
    # fanned white blades sweeping back from the front
    for a0, k, w in ((0.36, 0.95, 0.020), (0.46, 0.80, 0.012), (0.55, 0.70, 0.008)):
        img = over(img, WHITE, _wing(ay, V, 0.99, k, a0, w) * outer)
        img = over(img, BLACK, _wing(ay, V, 0.99, k, a0 + 0.020, 0.005) * outer * 0.9)
    hat = hatch_lines(ay, V, (1.0, -0.85), 0.050, 0.016) * ss(0.30, 0.50, ay) * (1.0 - ss(0.58, 0.64, ay))
    img = over(img, DARK, hat * outer * 0.6)
    # thin centre blades on the black
    img = over(img, GREY, stripe(ay, V, (0.0, 0.98), (0.15, 0.70), 0.006) * cov(ay - 0.0) * 0.55)
    return img


def front_face(U, V, y_axis=True):
    """Nose front and ears. V = z. Black bumper edge, white pin, red above with a white swoosh."""
    img = np.zeros(U.shape + (3,), np.float32) + BLACK
    img = over(img, RED, cov(0.083 - V))
    img = over(img, WHITE, cov(d_band(V, 0.073, 0.084)))
    sw = stripe(U, V, (-0.7, 0.10), (0.7, 0.19), 0.010) if y_axis else stripe(U, V, (0.6, 0.10), (1.0, 0.18), 0.010)
    img = over(img, WHITE, sw * cov(0.095 - V))
    return img


def nose_front(U, V):
    return front_face(U, V, True)


def nose_side(U, V):
    return front_face(U, V, False)


def rb_top(U, V):
    """Rear bumper top. U = y, V = x (about -0.87 at the back, -0.70 at the sides)."""
    ay = np.abs(U)
    img = np.zeros(U.shape + (3,), np.float32) + BLACK
    outer = cov(0.325 - ay)
    img = over(img, RED, outer)
    img = over(img, WHITE, cov(d_band(ay, 0.300, 0.326)))
    for a0, k, w in ((0.42, 0.9, 0.016), (0.52, 0.8, 0.008)):
        img = over(img, WHITE, _wing(ay, V, -0.87, k, a0, w) * outer)
    hat = hatch_lines(ay, V, (1.0, 0.85), 0.050, 0.017) * ss(0.33, 0.52, ay) * (1.0 - ss(0.58, 0.66, ay))
    img = over(img, DARK, hat * outer * 0.6)
    return img


def rb_back(U, V):
    """Rear bumper back and sides. V = z."""
    img = np.zeros(U.shape + (3,), np.float32) + BLACK
    img = over(img, RED, cov(0.105 - V))
    img = over(img, WHITE, cov(d_band(V, 0.095, 0.106)))
    return img


def panel(U, V):
    """Front panel above the nose, facing the driver. U = y, V = z."""
    img = np.zeros(U.shape + (3,), np.float32) + BLACK
    low = cov(0.225 - V) * cov(np.abs(U) - 0.03 + 0.0)
    hat = hatch_lines(U, V, (1.0, 0.0), 0.040, 0.012)
    img = over(img, RED, low)
    img = over(img, DARK, hat * low * 0.7)
    img = over(img, WHITE, cov(d_band(V, 0.225, 0.236)))
    return img


def solid_black(U, V):
    return np.zeros(U.shape + (3,), np.float32) + BLACK


# name: (u0, v0, width_m, height_m, fn)
ISLANDS = {
    "pod_out": (-0.60, 0.03, 1.06, 0.30, pod_out),
    "pod_top": (-0.02, -0.56, 0.32, 1.02, pod_top),
    "nose_top": (-0.70, 0.60, 1.40, 0.40, nose_top),
    "nose_front": (-0.70, 0.02, 1.40, 0.28, nose_front),
    "nose_side": (0.60, 0.02, 0.40, 0.28, nose_side),
    "rb_top": (-0.78, -0.92, 1.56, 0.28, rb_top),
    "rb_back": (-0.78, 0.02, 1.56, 0.28, rb_back),
    "rb_side": (-0.92, 0.02, 0.28, 0.28, rb_back),
    "panel": (-0.25, 0.10, 0.50, 0.40, panel),
    "black": (0.0, 0.0, 0.02, 0.02, solid_black),
}


class Atlas:
    def __init__(self, ppm):
        self.ppm = ppm
        self.pos = {}
        x = y = row_h = 0
        ok = True
        for name in sorted(ISLANDS, key=lambda n: -ISLANDS[n][3]):
            u0, v0, w, h, fn = ISLANDS[name]
            wp, hp = int(math.ceil(w * ppm)), int(math.ceil(h * ppm))
            if x + wp + 2 * PAD > ATLAS:
                x, y, row_h = 0, y + row_h, 0
            if y + hp + 2 * PAD > ATLAS:
                ok = False
            self.pos[name] = (x + PAD, y + PAD, wp, hp)
            x += wp + 2 * PAD
            row_h = max(row_h, hp + 2 * PAD)
        self.ok = ok

    def uv(self, name, u, v):
        u0, v0, w, h, _ = ISLANDS[name]
        px, py, wp, hp = self.pos[name]
        u = min(max(u, u0), u0 + w)
        v = min(max(v, v0), v0 + h)
        return ((px + (u - u0) * self.ppm) / ATLAS, (py + (v - v0) * self.ppm) / ATLAS)


def make_atlas():
    global PPM
    ppm = 900.0
    while True:
        a = Atlas(ppm)
        if a.ok:
            break
        ppm -= 25.0
    PPM = ppm
    return a


def paint_atlas(atlas):
    img = np.zeros((ATLAS, ATLAS, 3), np.float32) + BLACK
    for name, (u0, v0, w, h, fn) in ISLANDS.items():
        px, py, wp, hp = atlas.pos[name]
        x0, y0 = px - PAD, py - PAD
        ww, hh = wp + 2 * PAD, hp + 2 * PAD
        cols = (np.arange(ww) + 0.5 - PAD) / atlas.ppm + u0
        rows = (np.arange(hh) + 0.5 - PAD) / atlas.ppm + v0
        U, V = np.meshgrid(cols, rows)
        img[y0:y0 + hh, x0:x0 + ww] = fn(U, V)
    return np.clip(img, 0.0, 1.0)


def write_png(path, rgb):
    """Write an sRGB float image (row 0 = bottom, as Blender UVs) to an 8-bit PNG (row 0 = top)."""
    a = (np.clip(rgb, 0, 1) * 255.0 + 0.5).astype(np.uint8)[::-1]
    h, w, _ = a.shape
    raw = b"".join(b"\x00" + a[r].tobytes() for r in range(h))

    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + \
        chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b"")
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(png)


def load_image(path, name):
    old = bpy.data.images.get(name)
    if old:
        bpy.data.images.remove(old)
    img = bpy.data.images.load(path)
    img.name = name
    img.colorspace_settings.name = 'sRGB'
    return img


def mat_paint(name, img, rough=0.30, coat=0.85):
    m = bpy.data.materials.get(name)
    if m:
        bpy.data.materials.remove(m)
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes.get("Principled BSDF")
    b.inputs["Roughness"].default_value = rough
    b.inputs["Coat Weight"].default_value = coat
    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = img
    tex.interpolation = 'Linear'
    nt.links.new(tex.outputs["Color"], b.inputs["Base Color"])
    return m


# ------------------------------------------------------------------ UV assignment
def _black(atlas):
    u0, v0, w, h, _ = ISLANDS["black"]
    return "black", (lambda wp: (u0, v0))


def classify_pod(c, n):
    if n.z > 0.45:
        return "pod_top", (lambda w: (abs(w.y) - 0.40, w.x))
    outward = n.y * (1.0 if c.y > 0 else -1.0)
    if outward < -0.45:
        return "black", (lambda w: (0.0, 0.0))
    return "pod_out", (lambda w: (w.x, w.z))


def _ring_classifier(top, front, side, centre_x):
    def f(c, n):
        if n.z > 0.45:
            return top, (lambda w: (w.y, w.x))
        if n.z < -0.45:
            return "black", (lambda w: (0.0, 0.0))
        out = (c.x - centre_x) * n.x + c.y * n.y             # facing away from the kart centre?
        if out < 0:
            return "black", (lambda w: (0.0, 0.0))
        if abs(n.y) > abs(n.x):
            return side, (lambda w: (w.x, w.z))
        return front, (lambda w: (w.y, w.z))
    return f


classify_nose = _ring_classifier("nose_top", "nose_front", "nose_side", 0.30)
classify_rear = _ring_classifier("rb_top", "rb_back", "rb_side", -0.30)


def classify_panel(c, n):
    if n.x > 0.3:
        return "panel", (lambda w: (w.y, w.z))
    return "black", (lambda w: (0.0, 0.0))


CLASSIFIERS = {"pod": classify_pod, "nose": classify_nose, "rear": classify_rear, "panel": classify_panel}


def assign_uvs(o, kind, atlas, mat):
    """Per-corner UVs for object `o` by face class, then put `mat` on it. Removes any old vertex paint."""
    bpy.context.view_layer.update()
    me = o.data
    if "Col" in me.color_attributes:
        me.color_attributes.remove(me.color_attributes["Col"])
    uvl = me.uv_layers.get("UVMap") or me.uv_layers.new(name="UVMap")
    mw = o.matrix_world
    m3 = mw.to_3x3()
    cls = CLASSIFIERS[kind]
    for poly in me.polygons:
        n = (m3 @ poly.normal).normalized()
        c = mw @ poly.center
        island, proj = cls(c, n)
        for li in poly.loop_indices:
            w = mw @ me.vertices[me.loops[li].vertex_index].co
            u, v = proj(w)
            uvl.data[li].uv = atlas.uv(island, u, v)
    me.materials.clear()
    me.materials.append(mat)
    for p in me.polygons:
        p.material_index = 0

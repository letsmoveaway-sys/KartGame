#!/usr/bin/env python3
"""Register OSM raceway ways onto a KartDirectory layout SVG (flat polylines; blue = layout, grey = cut-throughs/other layouts, <line> = start/finish tick),
then report: fit residual, per-way distance to the layout line, and the S/F tick as lon/lat + nearest way + distance along it.

  python tools/kd_register.py --osm data/osm/kart_rowrah.osm --lat 54.5524 --lon -3.4420 --svg reference/kart_rowrah/kd_lakeland.svg --out overlay.png [--ways ids] [--exclude ids]
Without --ways every highway=raceway way is used. SVG parsing: tools/svg_polyline.py. KD maps are schematic (a few metres)."""
import argparse, json, math, sys, os, re, numpy as np
sys.path.insert(0, os.path.dirname(__file__))
import svg_polyline as sp
from scipy.spatial import cKDTree
import matplotlib; matplotlib.use("Agg"); import matplotlib.pyplot as plt

ap = argparse.ArgumentParser()
for k in ("--osm", "--out"): ap.add_argument(k, required=True)
ap.add_argument("--svg"); ap.add_argument("--png"); ap.add_argument("--tick-px", help="x,y of the S/F tick in the PNG (KD PNG thumbnails: blue = layout, light grey = other layouts)")
ap.add_argument("--lat", type=float, required=True); ap.add_argument("--lon", type=float, required=True)
ap.add_argument("--ways"); ap.add_argument("--exclude"); ap.add_argument("--json")
a = ap.parse_args()
d = json.load(open(a.osm)); N = {e["id"]: e for e in d["elements"] if e["type"] == "node"}
cl = math.cos(math.radians(a.lat)); xy = lambda n: ((N[n]["lon"] - a.lon) * 111320 * cl, (N[n]["lat"] - a.lat) * 110574)
ex = {int(x) for x in a.exclude.split(",")} if a.exclude else set()
Wy = {e["id"]: e for e in d["elements"] if e["type"] == "way"}
ids = [int(x) for x in a.ways.split(",")] if a.ways else [i for i, e in Wy.items() if e.get("tags", {}).get("highway") == "raceway" and i not in ex]
def dens(p, step=1.0):
    out = []
    for p0, p1 in zip(p[:-1], p[1:]):
        n = max(1, int(math.dist(p0, p1) / step)); out += [(p0[0] + (p1[0] - p0[0]) * i / n, p0[1] + (p1[1] - p0[1]) * i / n) for i in range(n)]
    out.append(p[-1]); return np.array(out)
P = {i: dens([xy(n) for n in Wy[i]["nodes"]]) for i in ids}
if a.png:
    from PIL import Image
    im = np.asarray(Image.open(a.png).convert("RGB"), int); bl = (abs(im[:, :, 0] - 27) < 40) & (abs(im[:, :, 1] - 117) < 40) & (abs(im[:, :, 2] - 188) < 40); gr = (abs(im[:, :, 0] - im[:, :, 1]) < 6) & (im[:, :, 0] >= 212) & (im[:, :, 0] <= 232)
    items = [("cls-1", np.argwhere(bl)[::3][:, ::-1].astype(float).copy()), ("cls-2", np.argwhere(gr)[::3][:, ::-1].astype(float).copy())]
    txt = ""; ticks = [tuple(float(v) for v in a.tick_px.split(","))] if a.tick_px else []
    ticks = [(x, -y) for x, y in ticks]
else:
    items, vb = sp.load(a.svg)
    txt = open(a.svg, encoding="utf8").read(); ticks = []
for m in re.finditer(r"<line\b([^>]*)/>", txt):
    g = lambda k: float(re.search(k + r'="([^"]+)"', m.group(1)).group(1)); ticks.append(((g("x1") + g("x2")) / 2, -(g("y1") + g("y2")) / 2))
def dense_px(p, step=2.0):
    out = []
    for p0, p1 in zip(p[:-1], p[1:]):
        n = max(1, int(np.hypot(*(p1 - p0)) / step)); out += [p0 + (p1 - p0) * i / n for i in range(n)]
    return np.array(out)
if a.png:
    Kb = items[0][1].copy(); Kg = items[1][1].copy()
else:
    Kb = np.vstack([dense_px(p) for c, p in items if "cls-1" in c and len(p) > 2]); Kg = np.vstack([dense_px(p) for c, p in items if "cls-2" in c] or [np.zeros((0, 2))])
Kb[:, 1] *= -1; Kg = Kg.copy(); Kg[:, 1] *= -1; Kall = np.vstack([Kb, Kg]); tree = cKDTree(Kall); tb = cKDTree(Kb)
pts = np.vstack(list(P.values())); best = None
for rot in range(0, 360, 15):
    for mir in (0, 1):
        th = math.radians(rot); R = np.array([[math.cos(th), -math.sin(th)], [math.sin(th), math.cos(th)]])
        if mir: R = R @ np.diag([-1, 1])
        q = pts @ R.T; s = float(((Kall.max(0) - Kall.min(0)) / (q.max(0) - q.min(0))).mean()); M = R * s; t = Kall.mean(0) - (pts @ M.T).mean(0)
        for it in range(80):
            X = pts @ M.T + t; dist, idx = tree.query(X); keep = dist <= np.quantile(dist, 0.7)
            A = X[keep]; B = Kall[idx[keep]]; ma, mb = A.mean(0), B.mean(0); A0 = A - ma; B0 = B - mb
            U, S, Vt = np.linalg.svd(A0.T @ B0); Rr = (U @ Vt).T
            if np.linalg.det(Rr) < 0: Vt[-1] *= -1; Rr = (U @ Vt).T
            sc = S.sum() / (A0 ** 2).sum(); M = sc * Rr @ M; t = sc * (Rr @ (t - ma)) + mb
        X = pts @ M.T + t; r = float(np.quantile(tree.query(X)[0], 0.7)); sc_ = math.sqrt(abs(np.linalg.det(M)))
        if best is None or r / sc_ < best[0]: best = (r / sc_, M.copy(), t.copy())
res, M, t = best; mpp = 1 / math.sqrt(abs(np.linalg.det(M))); tf = lambda X: X @ M.T + t; Minv = np.linalg.inv(M)
print("fit residual %.2f m (70%% trimmed), map scale %.3f m/px" % (res, mpp))
blen = 0 if a.png else sum(float(np.sum(np.hypot(*np.diff(p, axis=0).T))) for c, p in items if "cls-1" in c and len(p) > 2) * mpp
print("KD blue line length at fitted scale: %.0f m" % blen)
cls = {}
for i in ids:
    db = tb.query(tf(P[i]))[0] * mpp; L = sum(math.dist(P[i][j], P[i][j + 1]) for j in range(len(P[i]) - 1)); fr = float(np.mean(db < 6))
    cls[i] = "ON" if fr > 0.6 else "off"
    print(i, Wy[i]["tags"].get("name"), Wy[i]["tags"].get("sport"), "len %.0f m median %.1f m, %.0f%% within 6 m -> %s" % (L, np.median(db), 100 * fr, cls[i]))
onL = sum(sum(math.dist(P[i][j], P[i][j + 1]) for j in range(len(P[i]) - 1)) for i in ids if cls[i] == "ON"); print("length of ON ways %.0f m" % onL)
res_t = []
for tk in ticks:
    o = (np.array(tk) - t) @ Minv.T; lon = a.lon + o[0] / (111320 * cl); lat = a.lat + o[1] / 110574
    bi = min(ids, key=lambda i: np.min(np.hypot(*(P[i] - o).T))); dd = float(np.min(np.hypot(*(P[bi] - o).T)))
    # distance along way (way direction)
    ns = Wy[bi]["nodes"]; s = 0; bb = None
    for p0, p1 in zip(ns, ns[1:]):
        pa, pb = xy(p0), xy(p1); l = math.dist(pa, pb); u = max(0, min(1, ((o[0] - pa[0]) * (pb[0] - pa[0]) + (o[1] - pa[1]) * (pb[1] - pa[1])) / l ** 2))
        q = (pa[0] + u * (pb[0] - pa[0]), pa[1] + u * (pb[1] - pa[1])); e = math.dist(q, o)
        if bb is None or e < bb[0]: bb = (e, s + u * l)
        s += l
    Lw = s; print("S/F tick -> lon %.7f lat %.7f ; nearest way %d (%s) %.1f m off, %.0f m along it (way length %.0f m)" % (lon, lat, bi, Wy[bi]["tags"].get("name"), dd, bb[1], Lw))
    res_t.append({"lon": round(lon, 7), "lat": round(lat, 7), "way": bi, "dist_off_m": round(dd, 1), "along_way_m": round(bb[1]), "way_len_m": round(Lw)})
fig, ax = plt.subplots(figsize=(14, 9)); ax.scatter(Kg[:, 0], Kg[:, 1], s=1, c="#aaa"); ax.scatter(Kb[:, 0], Kb[:, 1], s=1, c="k")
for i in ids:
    X = tf(P[i]); ax.plot(X[:, 0], X[:, 1], lw=2, c="#e41a1c" if cls[i] == "ON" else "#1f78b4"); ax.annotate(str(i)[-4:], X[len(X) // 2], fontsize=8, color="#060")
    k = len(X) // 2; ax.annotate("", xy=X[min(k + 6, len(X) - 1)], xytext=X[k], arrowprops=dict(arrowstyle="->", color="m"))
for tk in ticks: ax.plot(*tk, "g*", ms=14)
ax.set_aspect("equal"); ax.axis("off"); plt.savefig(a.out, dpi=60, bbox_inches="tight")
if a.json: json.dump({"residual_m": round(res, 2), "ways_on": [i for i in ids if cls[i] == "ON"], "sf_ticks": res_t}, open(a.json, "w"), indent=1)
if os.environ.get("KD_NODE_REPORT"):
    for i in ids:
        ns = Wy[i]["nodes"]; X = tf(np.array([xy(n) for n in ns])); db = tb.query(X)[0] * mpp; on = db < 3.5
        runs = []; s = 0
        for k in range(1, len(ns) + 1):
            if k == len(ns) or on[k] != on[s]: runs.append((s, k - 1, bool(on[s]))); s = k
        print(i, "node runs (start,end,ON):", runs, "of", len(ns), "nodes")

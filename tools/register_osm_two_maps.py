#!/usr/bin/env python3
"""Fit OSM ways to one schematic map (--fit-map, same frame as --map), then classify the ways against a second map in the same frame.
Used for the KartDirectory Three Sisters SVG maps (Full/Club/Junior share one 1432x967 frame; the Club map fits OSM at 2.3 m)."""
import argparse, json, math, numpy as np
from scipy.spatial import cKDTree
from PIL import Image

ap = argparse.ArgumentParser()
for k in ("--osm", "--fit-map", "--map", "--ways"): ap.add_argument(k, required=True)
ap.add_argument("--lat", type=float, required=True); ap.add_argument("--lon", type=float, required=True); ap.add_argument("--out-json")
a = ap.parse_args()
d = json.load(open(a.osm)); N = {e["id"]: e for e in d["elements"] if e["type"] == "node"}; Wy = {e["id"]: e for e in d["elements"] if e["type"] == "way"}
cl = math.cos(math.radians(a.lat)); xy = lambda n: ((N[n]["lon"] - a.lon) * 111320 * cl, (N[n]["lat"] - a.lat) * 110574)
def dens(p, step=1.0):
    out = []
    for p0, p1 in zip(p[:-1], p[1:]):
        n = max(1, int(math.dist(p0, p1) / step)); out += [(p0[0] + (p1[0] - p0[0]) * i / n, p0[1] + (p1[1] - p0[1]) * i / n) for i in range(n)]
    out.append(p[-1]); return np.array(out)
ids = [int(x) for x in a.ways.split(",")]
P = {i: dens([xy(n) for n in Wy[i]["nodes"]]) for i in ids}
def px(path):
    im = np.asarray(Image.open(path).convert("RGB"), float) / 255.0; g = im.mean(axis=2); al = g < 0.92
    blk = np.argwhere(al & (g < 0.2)); gry = np.argwhere(al & (g >= 0.2))
    f = lambda q: np.c_[q[:, 1], -q[:, 0]].astype(float)
    return f(blk), f(gry)
K, Kg = px(a.fit_map); Kall = np.vstack([K, Kg]); tree = cKDTree(Kall)
pts = np.vstack(list(P.values())); best = None
for rot in (0, 90, 180, 270):
    for mir in (0, 1):
        th = math.radians(rot); R = np.array([[math.cos(th), -math.sin(th)], [math.sin(th), math.cos(th)]])
        if mir: R = R @ np.diag([-1, 1])
        q = pts @ R.T; s = float(((Kall.max(0) - Kall.min(0)) / (q.max(0) - q.min(0))).mean()); M = R * s; t = Kall.mean(0) - (pts @ M.T).mean(0)
        for it in range(60):
            X = pts @ M.T + t; dist, idx = tree.query(X); keep = dist <= np.quantile(dist, 0.7)
            A = X[keep]; B = Kall[idx[keep]]; ma, mb = A.mean(0), B.mean(0); A0 = A - ma; B0 = B - mb
            U, S, Vt = np.linalg.svd(A0.T @ B0); Rr = (U @ Vt).T
            if np.linalg.det(Rr) < 0: Vt[-1] *= -1; Rr = (U @ Vt).T
            sc = S.sum() / (A0 ** 2).sum(); M = sc * Rr @ M; t = sc * (Rr @ (t - ma)) + mb
        X = pts @ M.T + t; r = float(np.quantile(tree.query(X)[0], 0.7)); sc_ = math.sqrt(abs(np.linalg.det(M)))
        if best is None or r / sc_ < best[0]: best = (r / sc_, M.copy(), t.copy())
res, M, t = best; mpp = 1 / math.sqrt(abs(np.linalg.det(M))); print("fit residual %.2f m, %.3f m/px" % (res, mpp))
K2, K2g = px(a.map); tb = cKDTree(K2); tf = lambda X: X @ M.T + t
out = {}
for i in ids:
    db = np.median(tb.query(tf(P[i]))[0]) * mpp
    frac = float(np.mean(tb.query(tf(P[i]))[0] * mpp < 5))
    L = sum(math.dist(P[i][j], P[i][j + 1]) for j in range(len(P[i]) - 1))
    print(i, Wy[i]["tags"].get("name"), "len %.0f dBlack(median) %.1f m, %.0f%% of points within 5 m" % (L, db, 100 * frac)); out[i] = (db, frac)
# junior black line in OSM metres (for links)
Minv = np.linalg.inv(M); osm = (K2 - t) @ Minv.T
if a.out_json:
    json.dump({"osm_xy_m": osm[::3].round(2).tolist(), "origin": [a.lon, a.lat]}, open(a.out_json, "w"))
    print("dumped", len(osm[::3]), "points")
# S/F tick of the KD maps: line (320,370)-(279,312) in SVG px -> OSM metres
tick = np.array([[(320 + 279) / 2, -(370 + 312) / 2]]); tx = (tick - t) @ Minv.T
print("KD tick in OSM local m (x east, y north from %.4f,%.4f):" % (a.lat, a.lon), tx.round(1).tolist())
for i in ids:
    dd = np.min(np.hypot(*(P[i] - tx[0]).T)); 
    if dd < 40: print("  nearest way", i, Wy[i]["tags"].get("name"), "%.1f m" % dd)
if a.out_json:
    import matplotlib; matplotlib.use("Agg"); import matplotlib.pyplot as plt
    fig, ax = plt.subplots(figsize=(16, 10)); ax.scatter(osm[::4, 0], osm[::4, 1], s=2, c="k")
    for i in ids:
        ax.plot(P[i][:, 0], P[i][:, 1], lw=2); ax.annotate(str(i)[-3:], P[i][len(P[i]) // 2], fontsize=11, color="r")
        k = len(P[i]) // 2; ax.annotate("", xy=P[i][min(k + 6, len(P[i]) - 1)], xytext=P[i][k], arrowprops=dict(arrowstyle="->", color="m"))
    # other unnamed raceway-ish ways
    for e in d["elements"]:
        if e["type"] == "way" and e["id"] not in ids and e["id"] in (1208383436, 1208383437, 1208384873, 1208384874, 1208384875, 893420102, 893420103):
            p = dens([xy(n) for n in e["nodes"]]); ax.plot(p[:, 0], p[:, 1], "--", lw=1.5, c="gray"); ax.annotate(str(e["id"])[-4:], p[len(p) // 2], fontsize=9, color="b")
    ax.set_aspect("equal"); plt.savefig(a.out_json.replace(".json", ".png"), dpi=55, bbox_inches="tight")

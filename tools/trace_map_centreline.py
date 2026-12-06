#!/usr/bin/env python3
"""Trace a track centreline from a published TeamSport-style map PNG (transparent background, light track surface).
Hand waypoints (image px, in driving order, closed loop) are densified, snapped to the ridge of the surface distance transform, smoothed,
scaled so the closed length equals the published lap length. Writes overlay PNG and JSON {"points_m"} (x east, y south, m; point 0 = first waypoint).
  python tools/trace_map_centreline.py --png map.png --wp wp.json --length 580 --out trace.json --overlay ov.png [--thr 205]
wp.json: {"waypoints": [[x,y],...], "flip_x": false}"""
import argparse, json, math, numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage as ndi
ap = argparse.ArgumentParser(); ap.add_argument("--png", required=True); ap.add_argument("--wp", required=True); ap.add_argument("--length", type=float, required=True)
ap.add_argument("--out", required=True); ap.add_argument("--overlay", required=True); ap.add_argument("--thr", type=float, default=205); ap.add_argument("--snap", type=float, default=14); ap.add_argument("--skeleton", action="store_true")
a = ap.parse_args()
im = np.asarray(Image.open(a.png).convert("RGBA")).astype(int); al = im[:, :, 3] > 128; g = im[:, :, :3].mean(axis=2)
surf = ndi.binary_closing(ndi.binary_opening(al & (g > a.thr), iterations=1), iterations=2)
dt = ndi.distance_transform_edt(surf)
W = json.load(open(a.wp))["waypoints"]; P = np.array(W + [W[0]], float)
seg = np.r_[0, np.cumsum(np.hypot(*np.diff(P, axis=0).T))]; n = int(seg[-1] / 3); s = np.linspace(0, seg[-1], n, endpoint=False)
X = np.c_[np.interp(s, seg, P[:, 0]), np.interp(s, seg, P[:, 1])]
R = int(a.snap)
if a.skeleton:
    from skimage.morphology import skeletonize
    from scipy.sparse import coo_matrix
    from scipy.sparse.csgraph import dijkstra
    sk = skeletonize(surf); ys, xs = np.nonzero(sk); idx = -np.ones(sk.shape, int); idx[ys, xs] = np.arange(len(ys)); rows = []; cols = []; wts = []
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            if dy == 0 and dx == 0: continue
            y2 = ys + dy; x2 = xs + dx; ok = (y2 >= 0) & (y2 < sk.shape[0]) & (x2 >= 0) & (x2 < sk.shape[1]); j = np.full(len(ys), -1); j[ok] = idx[y2[ok], x2[ok]]; m = j >= 0
            rows += list(np.nonzero(m)[0]); cols += list(j[m]); wts += [math.hypot(dx, dy)] * int(m.sum())
    G = coo_matrix((wts, (rows, cols)), shape=(len(ys), len(ys))).tocsr(); skp = np.c_[xs, ys].astype(float)
    from scipy.spatial import cKDTree; kt = cKDTree(skp); nodes = [int(kt.query(p)[1]) for p in W + [W[0]]]; path = []
    for u, v in zip(nodes[:-1], nodes[1:]):
        dist, pred = dijkstra(G, indices=u, return_predecessors=True); seq = [v]
        while seq[-1] != u:
            seq.append(int(pred[seq[-1]]))
            if seq[-1] < 0: raise SystemExit("no skeleton path between waypoints %s and %s" % (skp[u], skp[v]))
        path += seq[::-1][:-1]
    Pp = skp[path]; seg2 = np.r_[0, np.cumsum(np.hypot(*np.diff(Pp, axis=0).T))]; n2 = int(seg2[-1] / 3); s2 = np.linspace(0, seg2[-1], n2, endpoint=False)
    X = np.c_[np.interp(s2, seg2, Pp[:, 0]), np.interp(s2, seg2, Pp[:, 1])]

def snap(p):
    x, y = int(round(p[0])), int(round(p[1])); best = None
    # search along the normal-less window: pick max dt weighted by closeness
    ys, xs = np.mgrid[max(0, y - R):y + R + 1, max(0, x - R):x + R + 1]
    sub = dt[ys, xs] - 0.15 * np.hypot(ys - y, xs - x); k = np.unravel_index(np.argmax(sub), sub.shape); return np.array([xs[k], ys[k]], float)
S = X.copy() if a.skeleton else np.array([snap(p) for p in X])
for _ in range(3): S = (np.roll(S, 1, 0) + 2 * S + np.roll(S, -1, 0)) / 4
pl = np.r_[np.hypot(*np.diff(np.vstack([S, S[:1]]), axis=0).T)]; Lpx = pl.sum(); m_per_px = a.length / Lpx
print("closed polyline %.0f px -> %.3f m/px for %.0f m; median ridge half-width %.1f px = width %.1f m" % (Lpx, m_per_px, a.length, np.median([dt[int(p[1]), int(p[0])] for p in S]), 2 * m_per_px * np.median([dt[int(p[1]), int(p[0])] for p in S])))
ov = Image.open(a.png).convert("RGBA"); bg = Image.new("RGBA", ov.size, (255, 255, 255, 255)); bg.alpha_composite(ov); d = ImageDraw.Draw(bg)
d.line([tuple(p) for p in S] + [tuple(S[0])], fill=(230, 0, 0, 255), width=3); d.ellipse([S[0][0] - 8, S[0][1] - 8, S[0][0] + 8, S[0][1] + 8], outline=(0, 160, 0, 255), width=4)
for i in range(0, len(S), max(1, len(S) // 12)): d.text((S[i][0] + 5, S[i][1] - 12), str(int(i * 3 * Lpx / (len(S) * 3) * m_per_px) if False else int(i / len(S) * a.length)) + "m", fill=(0, 0, 160, 255))
bg.convert("RGB").save(a.overlay)
pts = [[round(float((p[0] - S[0][0]) * m_per_px), 2), round(float((p[1] - S[0][1]) * m_per_px), 2)] for p in S]
json.dump({"points_px": [[round(float(p[0]),1), round(float(p[1]),1)] for p in S], "points_m": pts, "m_per_px": m_per_px, "length_m": a.length, "px_width_median": float(np.median([dt[int(p[1]), int(p[0])] for p in S]) * 2)}, open(a.out, "w"))

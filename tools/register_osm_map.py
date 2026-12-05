#!/usr/bin/env python3
"""Register OSM raceway ways onto a schematic layout map image (e.g. KartSim PNG with transparent bg: black = circuit, grey = pit lane).

  python tools/register_osm_map.py --osm data/osm/kart_rowrah.osm --lat 54.5524 --lon -3.4420 --map reference/kart_rowrah/kartsim_track_map.png \
      --ways 1002662905,1002662914 [--all-raceway] [--exclude ids] --out reference/kart_rowrah/overlay.png [--dump-centreline out.json]

Fits a similarity transform (scan of 8 orientations + trimmed ICP) from OSM metres to image pixels, reports per-way median distance (m) to the
black line and to the grey line, how much of the black line is covered, and writes an overlay PNG. Needs numpy scipy matplotlib scikit-image.
With --dump-centreline, writes the skeleton of the black line, ordered, resampled every --step metres, as {"points_lonlat": [[lon,lat],...]}
(an ordered closed loop traced from the registered map; accuracy is that of the schematic, a few metres).
"""
import argparse, json, math, numpy as np
import matplotlib; matplotlib.use("Agg")
import matplotlib.pyplot as plt
from scipy.spatial import cKDTree


def load(a):
    d = json.load(open(a.osm)); N = {e["id"]: e for e in d["elements"] if e["type"] == "node"}
    cl = math.cos(math.radians(a.lat))
    xy = lambda n: ((N[n]["lon"] - a.lon) * 111320 * cl, (N[n]["lat"] - a.lat) * 110574)
    W = {}
    ids = set(int(x) for x in a.ways.split(",")) if a.ways else set()
    ex = set(int(x) for x in a.exclude.split(",")) if a.exclude else set()
    for e in d["elements"]:
        if e["type"] != "way" or e["id"] in ex: continue
        t = e.get("tags", {})
        if e["id"] in ids or (a.all_raceway and t.get("highway") == "raceway"):
            W[e["id"]] = e
    return W, xy


def dens(p, step=1.0):
    out = []
    for p0, p1 in zip(p[:-1], p[1:]):
        n = max(1, int(math.dist(p0, p1) / step)); out += [(p0[0] + (p1[0] - p0[0]) * i / n, p0[1] + (p1[1] - p0[1]) * i / n) for i in range(n)]
    out.append(p[-1]); return np.array(out)


def main():
    ap = argparse.ArgumentParser()
    for k in ("--osm", "--map", "--out"): ap.add_argument(k, required=True)
    ap.add_argument("--lat", type=float, required=True); ap.add_argument("--lon", type=float, required=True)
    ap.add_argument("--ways"); ap.add_argument("--exclude"); ap.add_argument("--all-raceway", action="store_true")
    ap.add_argument("--trim", type=float, default=0.7); ap.add_argument("--dump-centreline"); ap.add_argument("--step", type=float, default=4.0)
    a = ap.parse_args()
    W, xy = load(a)
    P = {i: dens([xy(n) for n in w["nodes"]]) for i, w in W.items()}
    from PIL import Image; im = np.asarray(Image.open(a.map).convert('RGBA'), float) / 255.0; g = im[:, :, :3].mean(axis=2); al = (im[:, :, 3] > 0.5) & (g < 0.92)  # transparent or white background = empty
    blk = np.argwhere(al & (g < 0.2)); gry = np.argwhere(al & (g >= 0.2))
    K = np.c_[blk[:, 1], -blk[:, 0]].astype(float); Kg = np.c_[gry[:, 1], -gry[:, 0]].astype(float); Kall = np.vstack([K, Kg])
    tree = cKDTree(Kall); tb = cKDTree(K); tg = cKDTree(Kg) if len(Kg) else None
    pts = np.vstack(list(P.values()))
    best = None
    for rot in (0, 90, 180, 270):
        for mir in (0, 1):
            th = math.radians(rot); R = np.array([[math.cos(th), -math.sin(th)], [math.sin(th), math.cos(th)]])
            if mir: R = R @ np.diag([-1, 1])
            q = pts @ R.T; s = float(((Kall.max(0) - Kall.min(0)) / (q.max(0) - q.min(0))).mean())
            M = R * s; t = Kall.mean(0) - (pts @ M.T).mean(0)
            for it in range(60):
                X = pts @ M.T + t; dist, idx = tree.query(X); keep = dist <= np.quantile(dist, a.trim)
                A = X[keep]; B = Kall[idx[keep]]; ma, mb = A.mean(0), B.mean(0); A0 = A - ma; B0 = B - mb
                U, S, Vt = np.linalg.svd(A0.T @ B0); Rr = (U @ Vt).T
                if np.linalg.det(Rr) < 0: Vt[-1] *= -1; Rr = (U @ Vt).T
                sc = S.sum() / (A0 ** 2).sum(); M = sc * Rr @ M; t = sc * (Rr @ (t - ma)) + mb
            X = pts @ M.T + t; r = float(np.quantile(tree.query(X)[0], a.trim)); sc_ = math.sqrt(abs(np.linalg.det(M)))
            print("rot %3d mirror %d: trimmed residual %.1f px = %.2f m (%.3f m/px)" % (rot, mir, r, r / sc_, 1 / sc_))
            if best is None or r / sc_ < best[0]: best = (r / sc_, M.copy(), t.copy())
    res, M, t = best; scale = math.sqrt(abs(np.linalg.det(M))); mpp = 1 / scale
    print("BEST residual %.2f m, %.3f m/px" % (res, mpp))
    tf = lambda X: X @ M.T + t
    ver = {}
    for i, p in P.items():
        X = tf(p); db = tb.query(X)[0]; dg = tg.query(X)[0] if tg else np.full(len(X), 1e9)
        L = sum(math.dist(p[j], p[j + 1]) for j in range(len(p) - 1))
        mb_, mg_ = np.median(db) * mpp, np.median(dg) * mpp
        v = "BLACK" if mb_ < 4 else ("GREY" if mg_ < 4 else "OFF")
        ver[i] = v
        print(i, W[i]["tags"].get("name"), W[i]["tags"].get("sport"), "len %.0f m" % L, "dBlack %.1f m  dGrey %.1f m  %s" % (mb_, mg_, v))
    allX = tf(np.vstack(list(P.values()))); to = cKDTree(allX)
    unc = to.query(K)[0] * mpp > 5
    print("black-line pixels more than 5 m from any OSM way: %.1f%%" % (100 * unc.mean()))
    fig, ax = plt.subplots(figsize=(16, 9))
    if len(Kg): ax.scatter(Kg[:, 0], Kg[:, 1], s=1, c="#999")
    ax.scatter(K[:, 0], K[:, 1], s=1, c="k")
    cols = {"BLACK": "#e41a1c", "GREY": "#1f78b4", "OFF": "#ff7f00"}
    for i in P:
        X = tf(P[i]); ax.plot(X[:, 0], X[:, 1], color=cols[ver[i]], lw=2.2, alpha=.8); ax.annotate(str(i)[-5:], X[len(X) // 2], fontsize=8, color="#060")
        k = len(X) // 2; ax.annotate("", xy=X[min(k + 8, len(X) - 1)], xytext=X[k], arrowprops=dict(arrowstyle="->", color="m"))
    ax.set_aspect("equal"); ax.axis("off"); plt.savefig(a.out, dpi=60, bbox_inches="tight")
    if a.dump_centreline:
        from skimage.morphology import skeletonize
        sk = skeletonize(al & (g < 0.2)); ys, xs = np.nonzero(sk); S = set(zip(ys, xs))
        nb = lambda p: [(p[0] + dy, p[1] + dx) for dy in (-1, 0, 1) for dx in (-1, 0, 1) if (dy or dx) and (p[0] + dy, p[1] + dx) in S]
        start = min(S); path = [start]; seen = {start}
        while True:
            c = [q for q in nb(path[-1]) if q not in seen]
            if not c: break
            q = min(c, key=lambda q: math.hypot(q[0] - path[-1][0], q[1] - path[-1][1])); path.append(q); seen.add(q)
        print("skeleton px %d of %d traced (%.0f%%)" % (len(path), len(S), 100 * len(path) / len(S)))
        pp = np.array([(x, -y) for y, x in path], float); Minv = np.linalg.inv(M)
        osm = (pp - t) @ Minv.T
        seg = np.r_[0, np.cumsum(np.hypot(*np.diff(osm, axis=0).T))]
        n = int(seg[-1] / a.step); ss = np.linspace(0, seg[-1], n, endpoint=False)
        rs = np.c_[np.interp(ss, seg, osm[:, 0]), np.interp(ss, seg, osm[:, 1])]
        cl = math.cos(math.radians(a.lat))
        ll = [[round(a.lon + x / (111320 * cl), 7), round(a.lat + y / 110574, 7)] for x, y in rs]
        json.dump({"points_lonlat": ll, "length_m": round(float(seg[-1]), 1), "note": "traced from registered schematic; order is arbitrary (check direction)"}, open(a.dump_centreline, "w"))
        print("centreline length %.0f m, %d points" % (seg[-1], len(ll)))


if __name__ == "__main__": main()

#!/usr/bin/env python3
"""Measure asphalt width along a circuit centreline (OSM ways) from an Esri World Imagery aerial (Web-Mercator tile mosaic from tools/aerial_tiles.py).

  python tools/measure_track_width.py --osm data/osm/kart_whilton_mill.osm --ways id1,id2,... --aerial a.png --z 19 --tile-x0 X --tile-y0 Y --out widths.json [--check overlay.png]

The asphalt colour is learned from the pixels under the centreline (so it adapts to each site), pixels within --k sigma (Mahalanobis, RGB) count as asphalt.
Rays are cast perpendicular to the centreline on both sides, tolerating small gaps (painted lines); width = left+right asphalt extent, kerbs and
run-off excluded. The OSM centreline may be a few metres off the real centre, so the ray start is snapped to the nearest asphalt pixel. Typical error +-0.5 m.
Imagery (c) Esri/Maxar/Earthstar etc.: for measurement only, not stored in the repo.
"""
import argparse, json, math, numpy as np
from PIL import Image
from scipy import ndimage as ndi


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--osm", required=True); ap.add_argument("--ways", required=True); ap.add_argument("--aerial", required=True)
    ap.add_argument("--z", type=int, required=True); ap.add_argument("--tile-x0", type=int, required=True); ap.add_argument("--tile-y0", type=int, required=True)
    ap.add_argument("--out", required=True); ap.add_argument("--check"); ap.add_argument("--k", type=float, default=2.6); ap.add_argument("--step", type=float, default=5.0)
    a = ap.parse_args()
    d = json.load(open(a.osm)); N = {e["id"]: e for e in d["elements"] if e["type"] == "node"}; Wy = {e["id"]: e for e in d["elements"] if e["type"] == "way"}
    n2 = 2 ** a.z
    def px(lat, lon):
        x = (lon + 180) / 360 * n2; y = (1 - math.asinh(math.tan(math.radians(lat))) / math.pi) / 2 * n2
        return (x - a.tile_x0) * 256, (y - a.tile_y0) * 256
    im = np.asarray(Image.open(a.aerial).convert("RGB"), float)
    lat0 = N[Wy[int(a.ways.split(",")[0])]["nodes"][0]]["lat"]; mpp = 156543.03 * math.cos(math.radians(lat0)) / n2
    pts = []; seg_of = []
    for wid in map(int, a.ways.split(",")):
        P = np.array([px(N[n]["lat"], N[n]["lon"]) for n in Wy[wid]["nodes"]]); L = np.r_[0, np.cumsum(np.hypot(*np.diff(P, axis=0).T))]
        for s in np.arange(0, L[-1], a.step / mpp):
            i = min(np.searchsorted(L, s, side="right") - 1, len(P) - 2); t = (s - L[i]) / max(L[i + 1] - L[i], 1e-9)
            p = P[i] + (P[i + 1] - P[i]) * t; tg = (P[i + 1] - P[i]) / max(np.hypot(*(P[i + 1] - P[i])), 1e-9); pts.append((p, tg)); seg_of.append(wid)
    # learn asphalt colour from the median of small windows at centreline points
    samp = np.array([im[int(p[1]) - 1:int(p[1]) + 2, int(p[0]) - 1:int(p[0]) + 2].reshape(-1, 3).mean(0) for p, _ in pts])
    med = np.median(samp, 0); keep = np.linalg.norm(samp - med, axis=1) < np.percentile(np.linalg.norm(samp - med, axis=1), 70); mu = samp[keep].mean(0); cov = np.cov(samp[keep].T) + np.eye(3) * 4
    ic = np.linalg.inv(cov); diff = im - mu; m2 = np.einsum("...i,ij,...j->...", diff, ic, diff); mask = np.sqrt(m2) < a.k
    mask = ndi.binary_opening(mask, iterations=1)
    def asphalt(x, y):
        xi, yi = int(round(x)), int(round(y)); return 0 <= xi < mask.shape[1] and 0 <= yi < mask.shape[0] and mask[yi, xi]
    res = []; gap_tol = int(0.9 / mpp * 1) + 1; stepx = 0.5  # px steps
    for (p, tg), wid in zip(pts, seg_of):
        nrm = np.array([-tg[1], tg[0]])
        # snap to nearest asphalt along the normal (+-4 m)
        best = None
        for off in np.arange(-4 / mpp, 4 / mpp + 1e-6, 1.0):
            q = p + nrm * off
            if asphalt(*q) and (best is None or abs(off) < abs(best)): best = off
        if best is None: continue
        q0 = p + nrm * best; ext = []
        for sgn in (1, -1):
            r = 0.0; last = 0.0; miss = 0
            while r < 14 / mpp:
                r += stepx; q = q0 + sgn * nrm * r
                if asphalt(*q): last = r; miss = 0
                else:
                    miss += 1
                    if miss * stepx > 1.0 / mpp * 1.0 + 1: break
            ext.append(last)
        w = (ext[0] + ext[1]) * mpp
        res.append({"way": wid, "x_px": float(q0[0]), "y_px": float(q0[1]), "width_m": round(float(w), 2)})
    W = np.array([r["width_m"] for r in res])
    print("samples %d, m/px %.3f; width median %.1f m, p10 %.1f, p90 %.1f, min %.1f, max %.1f" % (len(W), mpp, np.median(W), *np.percentile(W, [10, 90]), W.min(), W.max()))
    by = {}
    for r in res: by.setdefault(r["way"], []).append(r["width_m"])
    for k, v in by.items(): print(" way %d: n=%d median %.1f min %.1f max %.1f" % (k, len(v), np.median(v), min(v), max(v)))
    json.dump({"m_per_px": mpp, "samples": res}, open(a.out, "w"))
    if a.check:
        import matplotlib; matplotlib.use("Agg"); import matplotlib.pyplot as plt
        fig, ax = plt.subplots(figsize=(12, 12)); ax.imshow(im.astype("uint8")); ax.imshow(np.ma.masked_where(~mask, mask), alpha=.3, cmap="autumn")
        ax.scatter([r["x_px"] for r in res], [r["y_px"] for r in res], c=W, s=14, cmap="cool", vmin=4, vmax=14)
        xs = [r["x_px"] for r in res]; ys = [r["y_px"] for r in res]; ax.set_xlim(min(xs) - 60, max(xs) + 60); ax.set_ylim(max(ys) + 60, min(ys) - 60); ax.axis("off"); plt.savefig(a.check, dpi=55, bbox_inches="tight")


if __name__ == "__main__": main()

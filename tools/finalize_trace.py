#!/usr/bin/env python3
"""Smooth (circular gaussian, sigma m), resample every step m, optional affine un-projection, rescale to the published length, write the track trace JSON.
  python tools/finalize_trace.py trace.json out.json --meta meta.json [--affine a,b,c,d]   # plan = inv([[a,b],[c,d]]) @ (img - p0)
meta.json: free-form keys copied into the output (direction, bridges (start_m/end_m refer to the traced px path: give bridge_px_index [i0,i1] pairs), width_m, sources, confidence, footprint_m ...)"""
import json, math, sys, numpy as np
from scipy.ndimage import gaussian_filter1d
src, out = sys.argv[1], sys.argv[2]; meta = json.load(open(sys.argv[sys.argv.index("--meta") + 1])); d = json.load(open(src))
P = np.array(d["points_px"], float)
if "--affine" in sys.argv:
    a, b, c, e = [float(v) for v in sys.argv[sys.argv.index("--affine") + 1].split(",")]; M = np.array([[a, b], [c, e]]); P = (P - P[0]) @ np.linalg.inv(M).T
else: P = P - P[0]
L0 = float(np.sum(np.hypot(*np.diff(np.vstack([P, P[:1]]), axis=0).T))); scale = meta["length_m"] / L0; P = P * scale
step = meta.get("step_m", 3.5); sig = meta.get("smooth_m", 3.0)
seg = np.r_[0, np.cumsum(np.hypot(*np.diff(np.vstack([P, P[:1]]), axis=0).T))]; Lm = seg[-1]
# densify to 0.5 m then smooth
n = int(Lm / 0.5); s = np.linspace(0, Lm, n, endpoint=False); Q = np.c_[np.interp(s, seg, np.r_[P[:, 0], P[0, 0]]), np.interp(s, seg, np.r_[P[:, 1], P[0, 1]])]
Q = np.c_[gaussian_filter1d(Q[:, 0], sig / 0.5, mode="wrap"), gaussian_filter1d(Q[:, 1], sig / 0.5, mode="wrap")]
seg2 = np.r_[0, np.cumsum(np.hypot(*np.diff(np.vstack([Q, Q[:1]]), axis=0).T))]; L2 = seg2[-1]; Q *= meta["length_m"] / L2; seg2 *= meta["length_m"] / L2
m = int(round(meta["length_m"] / step)); ss = np.linspace(0, meta["length_m"], m, endpoint=False)
R = np.c_[np.interp(ss, seg2, np.r_[Q[:, 0], Q[0, 0]]), np.interp(ss, seg2, np.r_[Q[:, 1], Q[0, 1]])]
# bridges: px index ranges of the raw path -> metres along the (rescaled) path
rawseg = np.r_[0, np.cumsum(np.hypot(*np.diff(np.vstack([P, P[:1]]), axis=0).T))] * (meta["length_m"] / (np.sum(np.hypot(*np.diff(np.vstack([P, P[:1]]), axis=0).T))))
bridges = []
for br in meta.get("bridges_px_index", []):
    bridges.append({"start_m": round(float(rawseg[br["i0"]]), 1), "end_m": round(float(rawseg[br["i1"]]), 1), "height_m": br["height_m"], "note": br.get("note", "")})
o = {k: v for k, v in meta.items() if k not in ("bridges_px_index", "step_m", "smooth_m")}
o["points_m"] = [[round(float(x), 2), round(float(y), 2)] for x, y in R]; o["bridges"] = bridges; o["bbox_m"] = [round(float(R[:, 0].max() - R[:, 0].min()), 1), round(float(R[:, 1].max() - R[:, 1].min()), 1)]
o["note_axes"] = "x east (image right), y south (image down) as drawn on the published map; point 0 = start; driving order"
json.dump(o, open(out, "w")); print("wrote", out, len(R), "points, length", meta["length_m"], "m, bbox", o["bbox_m"], "bridges", bridges)

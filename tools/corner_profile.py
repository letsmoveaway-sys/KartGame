#!/usr/bin/env python3
"""List corners (cumulative heading change over a sliding 30 m window >= thr) along a closed or open OSM way chain, from a start node index.
  python tools/corner_profile.py data/osm/kart_x.osm way_id[,way_id...] [start_dist_m] [thr_deg]"""
import json, math, sys
d = json.load(open(sys.argv[1])); N = {e["id"]: e for e in d["elements"] if e["type"] == "node"}; W = {e["id"]: e for e in d["elements"] if e["type"] == "way"}
ids = [int(x) for x in sys.argv[2].split(",")]; start = float(sys.argv[3]) if len(sys.argv) > 3 else 0; thr = float(sys.argv[4]) if len(sys.argv) > 4 else 35
lat0 = N[W[ids[0]]["nodes"][0]]["lat"]; cl = math.cos(math.radians(lat0))
P = []
for w in ids:
    for n in W[w]["nodes"]:
        p = ((N[n]["lon"]) * 111320 * cl, N[n]["lat"] * 110574)
        if not P or math.dist(P[-1], p) > 1e-6: P.append(p)
# resample 2 m
S = [0]
for a, b in zip(P, P[1:]): S.append(S[-1] + math.dist(a, b))
tot = S[-1]; closed = math.dist(P[0], P[-1]) < 3
import numpy as np
xs = np.arange(0, tot, 2.0); X = np.interp(xs, S, [p[0] for p in P]); Y = np.interp(xs, S, [p[1] for p in P])
if closed:
    k = int(start / 2) % len(xs); X = np.r_[X[k:], X[:k]]; Y = np.r_[Y[k:], Y[:k]]
hd = np.unwrap(np.arctan2(np.diff(Y), np.diff(X)))
w = 15  # 30 m window
print("total %.0f m closed=%s signed turning total %.0f deg (positive = anticlockwise)" % (tot, closed, math.degrees(hd[-1] - hd[0])))
i = 0; out = []
while i < len(hd) - w:
    dh = math.degrees(hd[i + w] - hd[i])
    if abs(dh) >= thr:
        j = i; s = np.sign(dh)
        while j < len(hd) - w and np.sign(math.degrees(hd[j + w] - hd[j])) == s and abs(math.degrees(hd[j + w] - hd[j])) >= thr * 0.5: j += 1
        tot_turn = math.degrees(hd[min(j + w, len(hd) - 1)] - hd[i]); out.append((i * 2, (j + w) * 2, tot_turn)); i = j + w
    else: i += 1
for a, b, t in out: print("%5.0f-%5.0f m  %s %4.0f deg" % (a, b, "LEFT " if t > 0 else "RIGHT", abs(t)))

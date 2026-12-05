#!/usr/bin/env python3
"""Sample a LiDAR DTM GeoTIFF (EPSG:27700, 1 m) along a track centreline -> elevation side file for the game.

  python3 tools/lidar_to_elevation.py data/tracks/<slug>.json data/lidar/<slug>.tif data/tracks/<slug>.lidar<year>.json \
      --year 2018 --source "Environment Agency LIDAR Composite DTM 1m, survey flown 2018-12-04 (tile SP6060)" [--trust "..."]

The origin lat/lon is read from the track JSON name ("origin LAT, LON", written by osm_to_track.py). Points are
converted to British National Grid with pyproj (no grid shift files: about 2-5 m error, the same as the Silverstone
import), bilinear-sampled, then smoothed: circular 9-point median, gaussian (default 6 m, the planning-adjusted
Silverstone value; use --sigma 14 for plain LiDAR) and a 6% gradient limit. `elevation_rel_smooth` is height relative
to the first point. Output keys match data/tracks/kart_silverstone_gp.planning2022.json. Then add
"elevation_file": "res://data/tracks/<slug>.lidar<year>.json" to the track JSON (osm_to_track.py --elevation-file).
Contains Environment Agency information (c) Environment Agency and/or database right, Open Government Licence v3.
"""
import argparse, json, math, re
import numpy as np
import rasterio
from scipy.ndimage import gaussian_filter1d, median_filter, map_coordinates
from pyproj import Transformer

R = 6371008.8


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("track"); ap.add_argument("tif"); ap.add_argument("out")
    ap.add_argument("--year", required=True); ap.add_argument("--source", required=True)
    ap.add_argument("--sigma", type=float, default=6.0)
    ap.add_argument("--trust", default="")
    ap.add_argument("--shift", default="0,0", help="east,north metres added to the sample positions (registration check)")
    a = ap.parse_args()
    t = json.load(open(a.track))
    m = re.search(r"origin (-?\d+\.\d+), (-?\d+\.\d+)", t["name"])
    lat0, lon0 = float(m.group(1)), float(m.group(2))
    pts = np.array([[p[0], p[1]] for p in t["centreline"]])
    n = len(pts)
    lat = lat0 - np.degrees(pts[:, 1] / R)
    lon = lon0 + np.degrees(pts[:, 0] / (R * math.cos(math.radians(lat0))))
    e, nn = Transformer.from_crs("EPSG:4326", "EPSG:27700", always_xy=True).transform(lon, lat)
    se, sn = [float(v) for v in a.shift.split(",")]
    e, nn = np.array(e) + se, np.array(nn) + sn
    ds = rasterio.open(a.tif)
    dtm = ds.read(1).astype(float)
    col = (e - ds.bounds.left) / ds.res[0] - 0.5
    row = (ds.bounds.top - nn) / ds.res[1] - 0.5
    raw = map_coordinates(dtm, [row, col], order=1, mode="nearest")
    seg = np.array([math.dist(pts[i], pts[(i + 1) % n]) for i in range(n)])
    step = float(seg.mean())
    med = median_filter(raw, size=9, mode="wrap")
    sm = gaussian_filter1d(med, a.sigma / step, mode="wrap")
    lim = 0.06
    for _ in range(50):   # gradient limit, forward and backward passes round the loop
        for idx in list(range(n)) + list(range(n - 1, -1, -1)):
            j = (idx + 1) % n
            d = sm[j] - sm[idx]
            mx = lim * seg[idx]
            if abs(d) > mx:
                c = (abs(d) - mx) / 2
                sm[idx] += math.copysign(c, d); sm[j] -= math.copysign(c, d)
    rel = sm - sm[0]
    grad = np.abs(np.diff(np.append(sm, sm[0])) / seg)
    out = {
        "about": "ESTIMATED elevation along the %s centreline (%d points, same order as the track file). Environment Agency LiDAR sampled along the traced centreline, smoothed. NOT an as-built survey." % (t["name"].split(" (")[0], n),
        "source": a.source + " Heights in metres above Ordnance Datum Newlyn.",
        "licence": "Open Government Licence v3.0, (c) Environment Agency copyright and/or database right.",
        "method": "bilinear sample of the 1 m DTM at each centreline point (WGS84 to British National Grid with pyproj, no grid shift, about 2-5 m error); circular 9-point median, %.0f m gaussian, 6%% gradient limit; relative to the first point." % a.sigma,
        "trust": a.trust or "MEDIUM for the overall shape, LOW for detail. LiDAR is real ground, but the centreline can sit a few metres off the true tarmac and the filter takes out sharp features such as kerb banks and short ramps.",
        "raw_ordnance_datum_m": [round(float(v), 2) for v in raw],
        "smooth_ordnance_datum_m": [round(float(v), 2) for v in sm],
        "elevation_rel_smooth": [round(float(v), 3) for v in rel],
        "stats": {"smooth_min": round(float(sm.min()), 2), "smooth_max": round(float(sm.max()), 2),
                  "range_m": round(float(sm.max() - sm.min()), 2), "smooth_max_gradient": round(float(grad.max()), 3),
                  "lap_length_m": round(float(seg.sum()), 0)},
    }
    json.dump(out, open(a.out, "w"), separators=(",", ":"))
    print(out["stats"], "raw range %.2f" % (raw.max() - raw.min()))


if __name__ == "__main__":
    main()

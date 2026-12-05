#!/usr/bin/env python3
"""OSM extract -> KartGame track JSON (centreline only; width and elevation come from later steps).

Usage:
  python3 tools/osm_to_track.py data/osm/<slug>.osm data/tracks/<slug>.json --name "Whilton Mill ..." \
      [--ways 123,456] [--tag sport=karting] [--origin LAT,LON] [--spacing 4] [--reverse] [--start-index N] \
      [--width 8] [--elevation-file res://data/tracks/<slug>.planning2024.json]

Input is either Overpass JSON (as map.osm for Silverstone) or OSM XML. Ways are picked by --ways (ids) or by
--tag (default sport=karting plus a highway tag); they are joined end to end into one closed loop, converted to
local metres (equirectangular about the origin; x east, y = -north, as Silverstone) and resampled every --spacing m.
The start/finish is point 0: pick it with --start-index (index in the written points) once you know where the
line is, and --reverse flips direction. Prints the loop length so it can be checked against the published length.
OSM data is ODbL: the written name carries "(c) OpenStreetMap contributors".
"""
import argparse, json, math, sys
import xml.etree.ElementTree as ET

R = 6371008.8


def load(path):
    txt = open(path, encoding="utf-8").read()
    nodes, ways = {}, {}
    if txt.lstrip().startswith("{"):
        d = json.loads(txt)
        for e in d["elements"]:
            if e["type"] == "node":
                nodes[e["id"]] = (e["lat"], e["lon"])
            elif e["type"] == "way":
                ways[e["id"]] = (e["nodes"], e.get("tags", {}))
    else:
        root = ET.fromstring(txt)
        for n in root.iter("node"):
            nodes[int(n.get("id"))] = (float(n.get("lat")), float(n.get("lon")))
        for w in root.iter("way"):
            ways[int(w.get("id"))] = ([int(x.get("ref")) for x in w.iter("nd")],
                                      {t.get("k"): t.get("v") for t in w.iter("tag")})
    return nodes, ways


def pick(ways, ids, tag):
    if ids:
        return [i for i in ids if i in ways]
    k, v = tag.split("=")
    return [i for i, (nd, t) in ways.items() if t.get(k) == v and "highway" in t and len(nd) >= 2]


def join(way_ids, ways):
    """Chain ways end to end (reversing where needed) into one node-id loop. Raises if it does not close."""
    segs = [list(ways[i][0]) for i in way_ids]
    chain = segs.pop(0)
    while segs:
        for j, s in enumerate(segs):
            if s[0] == chain[-1]:
                chain += s[1:]
            elif s[-1] == chain[-1]:
                chain += s[::-1][1:]
            elif s[-1] == chain[0]:
                chain = s[:-1] + chain
            elif s[0] == chain[0]:
                chain = s[::-1][:-1] + chain
            else:
                continue
            segs.pop(j)
            break
        else:
            raise SystemExit("ways do not join into one chain; left over: %d (pick ways with --ways)" % len(segs))
    if chain[0] != chain[-1]:
        raise SystemExit("chain is not closed (ends differ): check the way list or trace the gap by hand")
    return chain[:-1]


def smooth_loop(pts, factor=1.0):
    """Periodic interpolating spline through the nodes: rounds corners that a sparse OSM trace cut (e.g. 13 m node spacing)."""
    import numpy as np
    from scipy.interpolate import splprep, splev
    a = np.array(pts + [pts[0]])
    tck, _ = splprep([a[:, 0], a[:, 1]], s=0, per=True)
    total = sum(math.dist(pts[i], pts[(i + 1) % len(pts)]) for i in range(len(pts)))
    u = np.linspace(0, 1, max(200, int(total / 0.5)), endpoint=False)
    x, y = splev(u, tck)
    return list(zip(x.tolist(), y.tolist()))


def layout_points(spec_path, nodes, ways):
    """Ordered lat/lon list from a layout spec JSON: {"ways_in_order": [{"way": id, "node_index_slice": [a, b]} or
    {"link": name, "points_lonlat": [[lon, lat], ...]}]}. Used where one venue has several layouts built from slices of
    OSM ways plus short hand-built links (Three Sisters). Ways are taken in OSM direction (as listed); pass "reverse": true on an item to flip it."""
    spec = json.load(open(spec_path))
    out = []
    for item in spec["ways_in_order"]:
        if "link" in item:
            piece = [(la, lo) for lo, la in item["points_lonlat"]]
        else:
            ids = ways[item["way"]][0]
            sl = item.get("node_index_slice")
            ids = ids[sl[0]:sl[1]] if sl else ids
            piece = [nodes[n] for n in ids]
            if item.get("reverse"):
                piece = piece[::-1]
                piece = piece[::-1]
        for pt in piece:
            if not out or math.dist(to_xy(*out[-1], out[0]), to_xy(*pt, out[0])) > 0.3:
                out.append(pt)
    if math.dist(to_xy(*out[-1], out[0]), to_xy(*out[0], out[0])) < 0.3:
        out.pop()
    return out


def to_xy(lat, lon, o):
    x = math.radians(lon - o[1]) * R * math.cos(math.radians(o[0]))
    y = -math.radians(lat - o[0]) * R
    return x, y


def resample(pts, spacing):
    n = len(pts)
    seg = [math.dist(pts[i], pts[(i + 1) % n]) for i in range(n)]
    total = sum(seg)
    m = max(3, round(total / spacing))
    step = total / m
    out, i, acc = [], 0, 0.0
    for k in range(m):
        target = k * step
        while acc + seg[i] < target - 1e-9:
            acc += seg[i]
            i += 1
        t = (target - acc) / seg[i] if seg[i] else 0.0
        a, b = pts[i], pts[(i + 1) % n]
        out.append((a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t))
    return out, total


def auto_start(pts, spacing):
    """Index 40 m before the middle of the longest run of near-straight track."""
    n = len(pts)
    ang = []
    for i in range(n):
        a, b, c = pts[i - 1], pts[i], pts[(i + 1) % n]
        h1 = math.atan2(b[1] - a[1], b[0] - a[0]); h2 = math.atan2(c[1] - b[1], c[0] - b[0])
        ang.append(abs((h2 - h1 + math.pi) % (2 * math.pi) - math.pi))
    straight = [x < math.radians(3) for x in ang]
    best, bi, run, st = 0, 0, 0, 0
    for k in range(2 * n):
        i = k % n
        if straight[i]:
            if run == 0: st = k
            run += 1
            if run > best and run <= n: best, bi = run, st
        else:
            run = 0
    mid = (bi + best // 2) % n
    return (mid - int(40 / spacing)) % n


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("osm"); ap.add_argument("out")
    ap.add_argument("--name", required=True, help="SHORT menu name; the menu shows the text before ' ('")
    ap.add_argument("--about", default="", help="longer notes (address, what is guessed)")
    ap.add_argument("--ways", default="")
    ap.add_argument("--layout", default="", help="layout spec JSON (ways_in_order with node slices and links) instead of --ways")
    ap.add_argument("--start-lonlat", default="", help="LON,LAT: put point 0 at the nearest resampled point")
    ap.add_argument("--tag", default="sport=karting")
    ap.add_argument("--origin", default="")
    ap.add_argument("--spacing", type=float, default=4.0)
    ap.add_argument("--reverse", action="store_true")
    ap.add_argument("--smooth", action="store_true", help="spline through the nodes before resampling (sparse traces)")
    ap.add_argument("--start-index", type=int, default=0)
    ap.add_argument("--start", default="", help='"auto" = start 40 m before the middle of the longest straight (a GUESS: replace with the real line)')
    ap.add_argument("--width", type=float, default=8.0)
    ap.add_argument("--wall", default="tyres")
    ap.add_argument("--outer-surface", default="grass")
    ap.add_argument("--elevation-file", default="")
    a = ap.parse_args()
    nodes, ways = load(a.osm)
    if a.layout:
        ids = []
        ll = layout_points(a.layout, nodes, ways)
    else:
        ids = pick(ways, [int(x) for x in a.ways.split(",") if x], a.tag)
        if not ids:
            raise SystemExit("no ways picked")
        chain = join(ids, ways)
        ll = [nodes[n] for n in chain]
    o = tuple(float(x) for x in a.origin.split(",")) if a.origin else (
        sum(p[0] for p in ll) / len(ll), sum(p[1] for p in ll) / len(ll))
    xy = [to_xy(la, lo, o) for la, lo in ll]
    if a.reverse:
        xy = xy[::-1]
    if a.smooth:
        xy = smooth_loop(xy)
    pts, total = resample(xy, a.spacing)
    if a.start_lonlat:
        slo, sla = [float(v) for v in a.start_lonlat.split(",")]
        sxy = to_xy(sla, slo, o)
        a.start_index = min(range(len(pts)), key=lambda i: math.dist(pts[i], sxy))
    elif a.start == "auto":
        a.start_index = auto_start(pts, a.spacing)
    pts = pts[a.start_index:] + pts[:a.start_index]
    area = sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1] for i in range(len(pts)))
    # x east, y = -north: positive shoelace sum here is clockwise on the map
    print("direction of travel: %s on the map" % ("clockwise" if area > 0 else "anticlockwise"))
    name = "%s (OSM trace, (c) OpenStreetMap contributors, ODbL; origin %.5f, %.5f)" % (a.name, o[0], o[1])
    d = {"name": name}
    if a.about:
        d["about"] = a.about
    d.update({"width_m": a.width, "outer_surface": a.outer_surface})
    if a.wall != "tyres":
        d["wall"] = a.wall
    if a.elevation_file:
        d["elevation_file"] = a.elevation_file
    d["centreline"] = [[round(x, 1), round(y, 1), 0.0] for x, y in pts]
    with open(a.out, "w") as f:
        json.dump(d, f, separators=(",", ":"))
    print("ways %s | %d points | loop %.0f m | origin %.5f, %.5f" % (ids, len(pts), total, *o))


if __name__ == "__main__":
    main()

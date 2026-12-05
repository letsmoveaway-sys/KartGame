#!/usr/bin/env python3
"""Download OpenStreetMap data around a kart circuit (needs internet; the cloud sandbox blocks OSM, run on a laptop).

  python3 tools/fetch_osm.py --find "Whilton Mill"            # list karting/raceway features whose name matches (UK)
  python3 tools/fetch_osm.py --lat 52.26 --lon -1.12 --radius 600 --out data/osm/kart_whilton_mill.osm

Writes Overpass JSON (same format as map.osm; tools/osm_to_track.py reads it). OSM data is ODbL:
(c) OpenStreetMap contributors. Keep the header in the file.
"""
import argparse, json, urllib.parse, urllib.request

URLS = ["https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter"]


def run(q):
    last = None
    for u in URLS:
        try:
            req = urllib.request.Request(u, data=urllib.parse.urlencode({"data": q}).encode(),
                                         headers={"User-Agent": "kartgame-track-import/1.0"})
            return json.loads(urllib.request.urlopen(req, timeout=120).read())
        except Exception as e:  # try the next mirror
            last = e
    raise SystemExit("Overpass failed: %s" % last)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--find"); ap.add_argument("--lat", type=float); ap.add_argument("--lon", type=float)
    ap.add_argument("--radius", type=float, default=600); ap.add_argument("--out")
    a = ap.parse_args()
    if a.find:
        q = ('[out:json][timeout:90];area["ISO3166-1"="GB"]->.uk;'
             '(nwr(area.uk)["name"~"%s",i];nwr(area.uk)["sport"="karting"]["name"~"%s",i];);out tags center;' % (a.find, a.find))
        for e in run(q)["elements"]:
            c = e.get("center") or e
            print(e["type"], e["id"], c.get("lat"), c.get("lon"), e.get("tags", {}).get("name"), {k: v for k, v in e["tags"].items() if k in ("sport", "leisure", "highway")})
        return
    q = '[out:json][timeout:120];(way(around:%d,%f,%f);>;);out body;' % (a.radius, a.lat, a.lon)
    d = run(q)
    d.setdefault("license", "http://opendatacommons.org/licenses/odbl/1-0/")
    d["copyright"] = "OpenStreetMap and contributors"
    json.dump(d, open(a.out, "w"))
    print("wrote %s: %d elements" % (a.out, len(d["elements"])))


if __name__ == "__main__":
    main()

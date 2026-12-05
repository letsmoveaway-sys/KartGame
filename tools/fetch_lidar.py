#!/usr/bin/env python3
"""Download Environment Agency LIDAR Composite DTM 1 m (England) around a point via the Defra Data Services Platform WCS.

  python tools/fetch_lidar.py --lat 52.2766 --lon -1.0880 --half-size-m 800 --out data/lidar/kart_whilton_mill.tif

Output: GeoTIFF, EPSG:27700 (British National Grid), 1 m cells, float32 metres above Ordnance Datum Newlyn (nodata = float32 min, none inside this tile).
Needs: pip install pyproj (rasterio/numpy only for the optional stats printout).
Contains Environment Agency information (c) Environment Agency and/or database right, Open Government Licence v3.
"""
import argparse, json, math, sys, urllib.parse, urllib.request

WCS = "https://environment.data.gov.uk/spatialdata/lidar-composite-digital-terrain-model-dtm-1m/wcs"
COVERAGE = "13787b9a-26a4-4775-8523-806d13af58fc__Lidar_Composite_Elevation_DTM_1m"
UA = {"User-Agent": "kartgame-track-import/1.0"}


def to_bng(lat, lon):
    from pyproj import Transformer
    return Transformer.from_crs("EPSG:4326", "EPSG:27700", always_xy=True).transform(lon, lat)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--lat", type=float, required=True); ap.add_argument("--lon", type=float, required=True)
    ap.add_argument("--half-size-m", type=float, default=800); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    e, n = to_bng(a.lat, a.lon)
    h = a.half_size_m
    x0, x1 = math.floor(e - h), math.ceil(e + h)   # whole metres so the grid aligns with the 1 m source
    y0, y1 = math.floor(n - h), math.ceil(n + h)
    q = [("service", "WCS"), ("version", "2.0.1"), ("request", "GetCoverage"), ("coverageId", COVERAGE),
         ("format", "image/tiff"),
         ("subset", "E(%d,%d)" % (x0, x1)), ("subset", "N(%d,%d)" % (y0, y1)),
         ("subsettingCrs", "http://www.opengis.net/def/crs/EPSG/0/27700")]
    url = WCS + "?" + urllib.parse.urlencode(q)
    print("centre E/N %.1f %.1f; box E %d..%d N %d..%d" % (e, n, x0, x1, y0, y1))
    data = urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=300).read()
    if data[:4] not in (b"II*\x00", b"MM\x00*"):
        sys.exit("WCS did not return a GeoTIFF:\n" + data[:800].decode("utf8", "replace"))
    open(a.out, "wb").write(data)
    print("wrote %s (%.1f MB)" % (a.out, len(data) / 1e6))
    try:
        import rasterio, numpy as np
        with rasterio.open(a.out) as r:
            z = r.read(1, masked=True)
            print("size", r.width, "x", r.height, "res", r.res, "crs", r.crs, "nodata", r.nodata,
                  "z min/max %.1f/%.1f" % (float(z.min()), float(z.max())), "masked %.1f%%" % (100 * np.ma.getmaskarray(z).mean()))
    except ImportError:
        pass


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Welsh Government LiDAR 1 m DTM (Wales is not covered by the English Defra/EA service).

  python tools/fetch_lidar_wales.py --lat 53.0354 --lon -3.5832 --half-size-m 800 --out data/lidar/kart_glan_y_gors.tif

Looks up the 1 km tiles intersecting the box in DataMapWales' tile catalogue (WFS, layer
geonode:welsh_government_lidar_tile_catalogue_2020_2023, falling back to geonode:nrw_lidar_tile_catalogue_archive
(2000s-2010s NRW surveys)), downloads the public DTM GeoTIFF/zip tiles (no login), mosaics and crops them to the box.
Output: GeoTIFF, EPSG:27700, 1 m. Prints the survey date(s) of the tiles used.
Contains Natural Resources Wales / Welsh Government information (c) Welsh Government, Open Government Licence v3.
Needs: pip install pyproj rasterio numpy
"""
import argparse, io, json, math, sys, urllib.parse, urllib.request, zipfile

OWS = "https://datamap.gov.wales/geoserver/ows"
UA = {"User-Agent": "kartgame-track-import/1.0"}


def get(url, timeout=300):
    return urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=timeout).read()


def tiles(layer, x0, y0, x1, y1):
    q = urllib.parse.urlencode({"service": "WFS", "version": "2.0.0", "request": "GetFeature", "typeNames": layer,
                                "outputFormat": "application/json", "count": 50,
                                "cql_filter": "BBOX(geom,%d,%d,%d,%d)" % (x0, y0, x1, y1)})
    return json.loads(get(OWS + "?" + q))["features"]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--lat", type=float, required=True); ap.add_argument("--lon", type=float, required=True)
    ap.add_argument("--half-size-m", type=float, default=800); ap.add_argument("--out", required=True)
    a = ap.parse_args()
    from pyproj import Transformer  # import before rasterio (PROJ library clash otherwise segfaults on Windows)
    import rasterio, numpy as np
    e, n = Transformer.from_crs("EPSG:4326", "EPSG:27700", always_xy=True).transform(a.lon, a.lat)
    h = a.half_size_m; x0, x1, y0, y1 = math.floor(e - h), math.ceil(e + h), math.floor(n - h), math.ceil(n + h)
    feats = tiles("geonode:welsh_government_lidar_tile_catalogue_2020_2023", x0 + 1, y0 + 1, x1 - 1, y1 - 1)
    key = "dtm_link"
    if not feats:
        feats = tiles("geonode:nrw_lidar_tile_catalogue_archive", x0 + 1, y0 + 1, x1 - 1, y1 - 1); key = "dtm_url"
    if not feats: sys.exit("no Welsh LiDAR tiles cover this box (outside Wales?)")
    import tempfile, os
    tmp = tempfile.mkdtemp(prefix='wlidar_')

    def spool(b):  # rasterio.MemoryFile segfaults on some Windows builds; use real files
        p = os.path.join(tmp, 'tile%d.tif' % len(srcs)); open(p, 'wb').write(b); return rasterio.open(p)
    srcs = []
    for f in feats:
        p = f["properties"]; url = "https://" + p[key]
        print("tile", p.get("british_gr") or p.get("gb_ng"), "flown", p.get("date") or p.get("date_flown"), "year", p.get("year"), url)
        raw = get(url)
        if url.endswith(".zip"):
            z = zipfile.ZipFile(io.BytesIO(raw))
            for nm in z.namelist():
                if nm.lower().endswith((".tif", ".tiff")): srcs.append(spool(z.read(nm)))
        else:
            srcs.append(spool(raw))
    W, H = x1 - x0, y1 - y0
    canvas = np.full((H, W), -9999, "float32")  # row 0 = north edge (y1)
    for src in srcs:  # tiles are 1 m, grid-aligned: paste by coordinates (rasterio.merge crashes on MemoryFile datasets here)
        arr = src.read(1); t0 = src.transform; nd = src.nodata
        tx, ty = int(round(t0.c)), int(round(t0.f))  # top-left corner
        for r in range(arr.shape[0]):
            yy = ty - r
            if not (y0 < yy <= y1): continue
            row = arr[r]; xs = np.arange(arr.shape[1]) + tx
            m = (xs >= x0) & (xs < x1) & (row != nd if nd is not None else True)
            canvas[y1 - yy, xs[m] - x0] = row[m]
    mosaic = canvas[None]; tr = rasterio.transform.from_origin(x0, y1, 1.0, 1.0)
    prof = dict(driver="GTiff", height=mosaic.shape[1], width=mosaic.shape[2], count=1, dtype="float32", crs="EPSG:27700", transform=tr, nodata=-9999, compress="deflate")
    with rasterio.open(a.out, "w", **prof) as dst: dst.write(mosaic[0].astype("float32"), 1)
    z = np.ma.masked_equal(mosaic[0], -9999)
    print("wrote %s %dx%d z %.1f..%.1f nodata %.1f%%" % (a.out, mosaic.shape[2], mosaic.shape[1], z.min(), z.max(), 100 * np.ma.getmaskarray(z).mean()))


if __name__ == "__main__":
    main()

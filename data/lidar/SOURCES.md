# LiDAR DTM tiles (1 m, EPSG:27700 GeoTIFF, 1601 x 1601 m box centred on each circuit)

| File | Centre | Source | Survey |
|---|---|---|---|
| kart_whilton_mill.tif | 52.2766, -1.0880 | EA LIDAR Composite DTM 1 m (England) via Defra DSP WCS `environment.data.gov.uk/spatialdata/lidar-composite-digital-terrain-model-dtm-1m/wcs`, tools/fetch_lidar.py | National LIDAR Programme tile SP6060 flown 2018-12-04 (only survey covering the point) |
| kart_warden_law.tif | 54.84863, -1.42328 | same | NZ3550 flown 2017-12-08 **and** 2021-11-24 (both in the NLP index; the composite normally uses the latest = 2021) |
| kart_rowrah.tif | 54.5524, -3.4420 | same | NY0515 flown 2019-11-18 to 2019-12-01 |
| kart_three_sisters.tif | 53.5066, -2.6331 | same | SD5500 flown 2019-01-17..2019-02-14 and 2021-12-01..2022-01-19 (composite normally uses the latest = winter 2021/22) |
| kart_pfi.tif | 53.0385, -0.6610 | same | NLP tile SK8545 flown 2019-12-02..2019-12-09 |
| kart_glan_y_gors.tif | 53.0354, -3.5832 | **Welsh Government LiDAR** 1 km DTM tiles from DataMapWales (tile catalogue `geonode:welsh_government_lidar_tile_catalogue_2020_2023`, blobs at dmwproductionblob.blob.core.windows.net/lidar-zips/2020-22/dtm/), mosaicked by tools/fetch_lidar_wales.py. Public, no login | tiles SH9349, SH9449, SH9350, SH9450 all flown 2021-03-02 |

Survey dates for England come from the "National LIDAR Programme" tile index (data.gov.uk dataset, geojson), matched by polygon; the WCS itself does not report them. The EA composite uses the best available / most recent survey per cell, so the older flight in an overlap is probably not what is in the file (not verified).

Licences: England: Environment Agency, Open Government Licence v3 ("Contains Environment Agency information (c) Environment Agency and/or database right"). Wales: Welsh Government / Natural Resources Wales LiDAR, Open Government Licence v3 ("Contains Natural Resources Wales information (c) Natural Resources Wales and Database Right. All rights reserved" / Welsh Government 2020-22 survey).
| kart_daytona_tamworth.tif | 52.6228, -1.6405 | EA LIDAR Composite DTM 1 m via tools/fetch_lidar.py | NLP tile SK2000 flown 2021-02-13..2021-02-27 (only survey covering the point) |
| kart_rissington.tif | 51.8660, -1.6842 | same | NLP tile SP2015 flown 2020-01-18..2020-01-20 (only survey covering the point) |

"""Convert a 2020 Census urban area shapefile (zip) to a small CSV with WKT geometry.

Works with the cartographic boundary file (cb_2020_us_ua20_*.zip) and the TIGER/Line file
(tl_*_us_uac20.zip). The Part 3 UPDATE only needs GEOID20, NAME20 and the geometry, so by
default only rows whose NAME20 contains "Chicago" are written (a few KB, safe to commit).

Run from the project root (paths are relative to where you run it):
    pip install geopandas
    python python/p3_prepare_2020_urban.py evidence/cb_2020_us_ua20_corrected_500k.zip urban_2020_chicago.csv

Optional third argument = a different name filter (use "" to write every row; large file,
keep it out of git):
    python python/p3_prepare_2020_urban.py evidence/cb_2020_us_ua20_corrected_500k.zip urban_2020_all.csv ""

Then load it into the TEST dataset (create the dataset first: the first CREATE SCHEMA in
sql/p3_checks_and_change_test.sql). All STRING, so codes keep leading zeros:
    bq load --source_format=CSV --skip_leading_rows=1 --replace \
      seis-732-urban-biodiversity:BIODIVERSITY_PROJECT_TEST.URBAN_2020_STAGING urban_2020_chicago.csv \
      GEOID20:STRING,NAME20:STRING,geom_wkt:STRING

Or use the BigQuery console: Create table > Upload > CSV, with the schema above.
UNTESTED draft.
"""
import sys

import geopandas as gpd

src, dst = sys.argv[1], sys.argv[2]
name_filter = sys.argv[3] if len(sys.argv) > 3 else "Chicago"

gdf = gpd.read_file(src)
print("columns found:", list(gdf.columns))

needed = ["GEOID20", "NAME20"]
missing = [c for c in needed if c not in gdf.columns]
if missing:
    sys.exit(f"Missing expected column(s) {missing}. Edit `needed` to match the columns listed above.")

gdf = gdf.to_crs(4326)  # BigQuery GEOGRAPHY expects WGS84 longitude/latitude
if name_filter:
    gdf = gdf[gdf["NAME20"].str.contains(name_filter, case=False, na=False)]

out = gdf[needed].astype(str).copy()
out["geom_wkt"] = gdf.geometry.apply(lambda g: g.wkt)
out.to_csv(dst, index=False)

print(f"wrote {len(out)} rows to {dst}")
print(out[["GEOID20", "NAME20"]].to_string(index=False))
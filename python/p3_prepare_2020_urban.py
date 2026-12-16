"""Convert the 2020 Census urban area shapefile (zip) to a CSV with WKT geometry, all rows.

P4 version of p3_prepare_2020_urban.py: writes every urban area (2,644 rows, about 19 MB)
and keeps the attribute columns the P4 pipeline needs.

Run from the project root:
    pip install geopandas
    python python/p4_prepare_2020_urban.py evidence/cb_2020_us_ua20_corrected_500k.zip urban_2020_all.csv

Optional third argument = a NAME20 filter for testing, e.g. "Chicago".

Then upload urban_2020_all.csv to BIODIVERSITY_PROJECT_RAW.URBAN_2020_STAGING through the
BigQuery console (Create table > Upload > CSV, Header rows to skip = 1,
Write preference = Overwrite table) with this schema:
GEOID20:STRING,UACE20:STRING,NAME20:STRING,NAMELSAD20:STRING,LSAD20:STRING,ALAND20:INTEGER,AWATER20:INTEGER,geom_wkt:STRING

The output file is large and derived, so keep it out of git (see .gitignore).
"""
import sys

import geopandas as gpd

if len(sys.argv) < 3:
    sys.exit("Usage: python python/p4_prepare_2020_urban.py INPUT_ZIP OUTPUT_CSV [NAME_FILTER]")

src, dst = sys.argv[1], sys.argv[2]
name_filter = sys.argv[3] if len(sys.argv) > 3 else ""

gdf = gpd.read_file(src)
print("columns found:", list(gdf.columns))

cols = ["GEOID20", "UACE20", "NAME20", "NAMELSAD20", "LSAD20", "ALAND20", "AWATER20"]
missing = [c for c in cols if c not in gdf.columns]
if missing:
    sys.exit(f"Missing expected column(s) {missing}. Columns found: {list(gdf.columns)}")

gdf = gdf.to_crs(4326)  # BigQuery GEOGRAPHY expects WGS84 longitude/latitude
if name_filter:
    gdf = gdf[gdf["NAME20"].str.contains(name_filter, case=False, na=False)]

out = gdf[cols].copy()
for c in ["GEOID20", "UACE20", "NAME20", "NAMELSAD20", "LSAD20"]:
    out[c] = out[c].astype(str)            # keep leading zeros in codes
for c in ["ALAND20", "AWATER20"]:
    out[c] = out[c].astype("int64")

invalid = int((~gdf.geometry.is_valid).sum())
out["geom_wkt"] = gdf.geometry.apply(lambda g: g.wkt)
out.to_csv(dst, index=False)

print(f"wrote {len(out)} rows to {dst} "
      f"({invalid} invalid geometries; BigQuery make_valid repairs them)")
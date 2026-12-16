# P4 --- Deliver a data product

## Final data product: Urban Biodiversity dashboard

**Live report:** [Urban Biodiversity (Data Studio)](https://datastudio.google.com/s/r9yBgwkw2CI)

![Urban Biodiversity dashboard](../evidence/p4-dashboard-snap.png)

The dashboard is a Google Data Studio report on the `BIODIVERSITY_PROJECT_SERVING` dataset. It shows iNaturalist observations (via GBIF) that fall inside US Census urban areas, from 2016 to 2026.

**Components**
- **Map.** Urban area boundaries are drawn as filled shapes, with observation points on top. Each observation is shown inside the boundary version it was matched to: the 2010 Census shape before the 2020 vintage took effect, and the 2020 shape after. Hovering over a point shows the species and the observation date.
- **Monthly histogram.** Observation counts by month. Clicking a bar filters the map and the table to that month.
- **Species table.** Species ranked by observation count, with family and class included for context, for the selected urban area and time period. 
    - In the Chicago urban area, the top species are American robin (*Turdus migratorius*), monarch butterfly (*Danaus plexippus*) common eastern bumble bee (*Bombus impatiens*) and Canada goose (*Branta canadensis*).
- **Controls.** An urban area dropdown and a date range picker.

**Serving design**
- `URBAN_MAP_FEATURE` combines observation points and boundary shapes into one table. That way the map, the histogram, the table and every filter share one data source. It is partitioned by `month_start` and clustered by `urban_area_name` and `feature_type`, so a filtered dashboard query reads only the months and area it needs.
- Boundary geometries are simplified (`ST_SIMPLIFY`) and observation points are snapped to a grid in `URBAN_OBSERVATION_POINT`. This keeps map rendering quick and limits how precisely any one observation's location can be read.
- Counts use distinct `gbifid` values, so the urban area boundary rows in the shared table never inflate totals.

**Limitations**
- The table follows the map's filters, not its zoom or pan position.
- The Google Maps chart draws a limited number of rows, so very large areas over long date ranges do not show every urban area and point.


## Log of pipeline changes between P3 and P4

| # | Area | P3 state | P4 change | Why | Code |
|---|---|---|---|---|---|
| 1 | Source scope | All GBIF datasets, `eventdate >= 2026-01-01` | Only **iNaturalist Research-grade Observations** (`datasetkey = 50c9509d-22c7-4a22-a47d-8c48425ef4a7`), `eventdate >= 2016-01-01` | One consistent, community-verified source and ten years of history | [p4_ingest.sql](../sql/p4_ingest.sql) |
| 2 | Raw columns | `SELECT *` (every source column) | Only the 28 columns the pipeline uses | BigQuery bills by columns read; this is the largest cost saving | [p4_ingest.sql](../sql/p4_ingest.sql) |
| 3 | Raw table | `GBIF_RAW`, partitioned by day, never refreshed for existing IDs | New `GBIF_INAT_RAW`, partitioned by **month**, clustered by `specieskey, gbifid`; `MERGE` updates a row when GBIF re-interprets it | ~130 partitions instead of ~4,000; fixes the P2 "existing IDs never refreshed" gap. `GBIF_RAW` is left untouched so P2/P3 results stay reproducible | [p4_ingest.sql](../sql/p4_ingest.sql) |
| 4 | Load history | None | `LOAD_LOG` row per load step (rows affected, table count, source, filters) | P2/P3 follow-up item | [p4_ingest.sql](../sql/p4_ingest.sql) |
| 5 | Census vintages | Only 2010 loaded; P3 test loaded 2020 Chicago but kept `census_year = 2010` | All 2,644 **2020** urban areas loaded with `census_year = 2020`, next to the 2010 rows | Version key becomes `geo_id_2020` as intended | [p4_ingest.sql](../sql/p4_ingest.sql) · [p4_prepare_2020_urban.py](../python/p4_prepare_2020_urban.py) |
| 6 | Boundary validity dates | Derived from `LEAD()` over census years in the data | Hardcoded reference table `REF_CENSUS_VINTAGE` with `valid_from` / `valid_to` per vintage | The Census files carry no effective dates; a small reference table states the rule once and is easy to change or extend for 2030 | [p4_curate.sql](../sql/p4_curate.sql) |
| 7 | Spatial join | One `CROSS JOIN` of every observation with every polygon of every vintage, date test in `WHERE`, `ST_AREA` recomputed per match | One `ST_INTERSECTS` join **per vintage**: only observations dated in that vintage's window, against only that vintage's polygons; `area_m2` precomputed | Each pass is a plain two-table spatial join that BigQuery can index; partition pruning reads only the months in the window; an observation can never be matched to the wrong census | [p4_curate.sql](../sql/p4_curate.sql) |
| 8 | Bridge table | Spatial match was a CTE inside the fact build | `OBS_URBAN_MATCH` (gbifid → version_key) | Can be checked on its own (no double matches, right vintage) | [p4_curate.sql](../sql/p4_curate.sql) |
| 9 | Fact table | `FACT_GBIF_OCCURRENCE`, clustered by `version_key, specieskey` | New `FACT_INAT_OBSERVATION` with `geo_id`, `census_vintage`, iNaturalist ID and URL, `is_countable` flag; partitioned by month, clustered by `geo_id, family, genus, specieskey` | Clustering matches how the map filters (urban area, then taxon) | [p4_curate.sql](../sql/p4_curate.sql) |
| 10 | Date dimension | Built from min/max of the observations (a scan) | Generated from 2016-01-01 to today, with the boundary vintage for each date | No scan of observation data | [p4_curate.sql](../sql/p4_curate.sql) |
| 11 | Taxon dimension | None | `DIM_TAXON`, one row per `taxonkey` | Filter lists without reading the fact | [p4_curate.sql](../sql/p4_curate.sql) |
| 12 | Serving | `URBAN_LEAST_OBSERVED_SPECIES` for 2026 only, Looker views | `URBAN_BOUNDARY_VERSION`, `URBAN_OBSERVATION_POINT`, `URBAN_SPECIES_DAILY`, `V_TAXON_FILTER`; any date range, any urban area, any taxon | Tool-neutral tables shaped for the map product | [p4_serving.sql](../sql/p4_serving.sql) |
| 13 | Point stewardship | Points snapped to 0.01° (~1 km) | Snapped to 0.001° (~100 m), set by one parameter | Common species maps need finer points; iNaturalist already obscures threatened taxa, and the 10 km uncertainty rule removes those records | [p4_serving.sql](../sql/p4_serving.sql) |
| 14 | Checks | P3 single-number check | Grain, no double matches, date-correct vintage, overlap, Chicago 2019 vs 2020, Serving ↔ Curated reconciliation, map vertex limit, bytes billed | Proves the new versioning works | [p4_checks.sql](../sql/p4_checks.sql) |

## Pipeline Flow and Schema 

Flow diagram of the final data pipeline from source to serving product.
![pipeline_diagram.png](../evidence/pipeline_diagram.png)

**SQL Run Order**
| Step | Script | Reads | Writes |
|---|---|---|---|
| 0 | `python/p3_prepare_2020_urban.py` + console upload | 2020 shapefile zip | `RAW.URBAN_2020_STAGING` |
| 1 | [p2_ingest.sql](../sql/p2_ingest.sql) | GBIF public table (once), 2010 public boundaries, 2020 staging | `GBIF_INAT_RAW`, `URBAN_RAW`, `LOAD_LOG` |
| 2 | [p2_curate.sql](../sql/p2_curate.sql) | Raw only | `REF_CENSUS_VINTAGE`, `DIM_URBAN_AREA`, `DIM_DATE`, `DIM_TAXON`, `OBS_URBAN_MATCH`, `FACT_INAT_OBSERVATION` |
| 3 | [p3_serving.sql](../sql/p3_serving.sql) | Curated only | Serving tables and view |
| 4 | [p4_checks.sql](../sql/p4_checks.sql) | Curated and Serving | — |

Schema diagram of curated layer
![er_diagram.png](../evidence/er_diagram.png)

## P4 Pipeline re-run checks

Checks ran after updates were made to the pipeline for the P4 data product.

| Check | Expected | Observed |
|---|---|---|
| Raw rows = fact rows = distinct gbifid | equal | all three equal 67802730 |
| Double matches in `OBS_URBAN_MATCH` | 0 | 0 |
| Observations assigned to the wrong vintage | 0 | 0 |
| Overlapping urban areas within a vintage | 0 | 0 |
| Chicago 2019 → `16264_2010`, 2020 → `16264_2020` | switch at 2020-01-01 | True - year and version key switched on 2020-01-01 |
| Curated countable = Serving points = Serving daily sum | equal | all three equal 25012069 |
| Largest simplified boundary | < 1,000,000 vertices | 1,070,306 |


### AI and tool-use note

AI assistance was used to draft the P4 SQL revisions to the pipeline and the 2020 boundary preparation python script. All SQL is reviewed and run by me in BigQuery, and the results in section 5
come from those runs.
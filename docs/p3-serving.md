# P3 --- Serving, Reliability, Quality & Lineage

## 1. Build a Serving output

### Audience and analytical question

**Audience:** Conservationists and urban planners interested in
biodiversity observations within U.S. urban areas.

**Analytical question:** What species observations have been
made within urban areas over time? Specifically, what are the least observed species in Chicago, IL during 2026?

### Serving object V_LEAST_OBSERVED_SPECIES

[V_LEAST_OBSERVED_SPECIES](../sql/p3_serving.sql#L7) 

One row = one urban area (geo_id). The nested array V_LEAST_OBSERVED_SPECIES holds that urban area's least observed species for 2026, each with its observation count, kingdom/class, rank, tie count, and a nested array of monthly counts.

"Least observed" = lowest observation counts. Rank uses RANK(), so species with the same count share a rank and ALL ties are kept: rank <= 50 returns every species whose rank is 50 or better, including the whole tie group at that rank. (In Chicago 2026, 1,158 species tie at one observation, so all 1,158 are listed.) This is to capture all species with one observation in an area as opposed to arbitrarily excluding some singly observed species.

The V_LEAST_OBSERVED_SPECIES is built as a nested table in BigQuery to take advantage of the benefits this structure can provide for easier querying down the line.

### Serving Queries

[Chicago Least Observed Species Overview SQL](../sql/p3_serving.sql#L159) 

[Chicago Least Observed Species Overview Query Results](../evidence/p3-serving-chicago-overview.xlsx) 

This serving query limits V_LEAST_OBSERVED_SPECIES serving table to the Chicago IL--IN urban area and groups the results by species Kingdom and Class. I will be using this serving query to evaluate if changes in the urban area boundaries in the next step impact the reported species observations.

[Chicago Least Observed Species Detail SQL](../sql/p3_serving.sql#L165) 

[Chicago Least Observed Species Detail Query Results](../evidence/p3-serving-chicago.xlsx) 

This serving query selects columns of interest from the V_LEAST_OBSERVED_SPECIES serving table for the Chicago IL--IN urban area. This results in a truncated serving table for just our area of interest.

### Preliminary Geographic Visuals

I wanted to view and include a preliminary visual created from this serving layer in Google Data Studio, so I could view the urban area boundary changes that will take place next step.

[Chicago Observation and Urban Area Visual](../evidence/p3-serving-chicago-vis.pdf)

### Serving build results

This is the serving build step added to p2-build.md :

**Build the Serving layer**
-   Prerequisite: `FACT_GBIF_OCCURRENCE` and `DIM_URBAN_AREA` have been built.
-   Input: the Curated tables
-   Run the Serving script to create the countable-observation rule, the nested Serving table, and the Looker Studio views:
    -   `V_URBAN_OBSERVATION` (Curated view) keeps fact rows assigned to an urban area (`version_key` not NULL) that have a `specieskey`, an `occurrencestatus` of PRESENT, and coordinate uncertainty of 10 km or less.
    -   `URBAN_LEAST_OBSERVED_SPECIES` is the Serving table. One row is one urban area (`geo_id`) for 2026. A nested array holds that area's least observed species, with `observation_count`, `kingdom`, `class`, rank, tie count, and nested monthly counts. The rank uses `RANK()` by observation count, so tied species share a rank and the whole tie group is kept.
    -   Flat views for Looker Studio: species table, monthly counts, snapped observation points, simplified boundaries, count distribution, and a combined map layer (`V_URBAN_MAP_LAYERS`) holding boundaries and points together.
-   Code: [Countable-observation view](../sql/p3_serving.sql#L7) · [Serving table](../sql/p3_serving.sql#L42) · [Looker views](../sql/p3_serving.sql#L117) · 


## 2. Check one Serving number

### Selected measure and independent check

**Measure:** `observation_count`

**What it measures:** The number of countable observations of one species in one urban area during 2026. It is the sum of that species' nested monthly counts.


**Curated source field(s) and rule:** 

`urban_area_observation_count` counts rows in the Curated view `V_URBAN_OBSERVATION`, grouped by `geo_id` and `specieskey` for 2026. A `FACT_GBIF_OCCURRENCE` row is included only when:
- `version_key` is not NULL (the point was assigned to an urban area),
- `specieskey` is not NULL,
- `occurrencestatus` is PRESENT or NULL,
- `coordinateuncertaintyinmeters` is 10,000 m or less, or NULL, and
- the coordinates are valid.

[Serving Observed SQL](../sql/p3_checks_change_test.sql#L5)

[Upstream Expected SQL](../sql/p3_checks_change_test.sql#L11)

### Expected (upstream) versus Observed (serving)

| Measure | Expected from Raw | Observed in Serving | Difference |
|---|---|---|---|
| observation_count in the Chicago urban area | 123,294 | 123,294 | 0 |

**What this comparison checks:** The expected counts come from `GBIF_RAW` and `URBAN_RAW` only, without referencing the curated layer `FACT_GBIF_OCCURRENCE`, `DIM_URBAN_AREA` or the Serving table. This query de-duplicates `gbifid`, applies the same species, status and uncertainty rules, and assigns geographic points with `ST_INTERSECTS` against the Chicago polygon. It then groups by species and ranks with `RANK()`. The comparison validates the Curated spatial assignment, the countable-observation rule, the grouping by `geo_id` and `specieskey`, and the tie-aware ranking that produced the Serving list.

### Extend the P2 field / measure trace

| Trace step | Field | BigQuery Object | Observed Count | Transformation / rule |
|:---:|:---:|:---:|:---:|:---:|
| Source | gbifid | bigquery-public-data.gbif.occurrences | 3,729,438,201 | Original GBIF occurrence identifier |
| Raw | gbifid | BIODIVERSITY_PROJECT_RAW.GBIF_RAW | 4,478,374 | Preserved as STRING; source filtered to U.S. records with eventdate >= 2026-01-01; latest lastinterpreted selected per ID during ingestion |
| Curated | gbifid | BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE | 4,478,374 | Selected unchanged from gbif_base; one fact row per GBIF ID, with spatial assignment stored separately in nullable version_key |
| Serving | urban_area_observation_count | BIODIVERSITY_PROJECT_SERVING.URBAN_LEAST_OBSERVED_SPECIES | 4,248,979 (sum across all urban areas) | Counts gbifid rows in the Curated view V_URBAN_OBSERVATION for 2026. A row counts only if version_key is not NULL (assigned to an urban area), specieskey is not NULL, occurrencestatus is PRESENT or NULL, coordinate uncertainty is 10 km or less (or NULL), and the coordinates are valid. Rows are grouped by geo_id (urban area), and each Serving row stores its urban area's total. |

------------------------------------------------------------------------

## 3. Change one number and trace it

### A. Same-input rerun

Serving results before and after re-run

| Comparison | Initial run | Same-input Rerun | Match? |
|---|---|---|---|
| URBAN_LEAST_OBSERVED_SPECIES nested row count | 3410 | 3410 | yes |
| URBAN_LEAST_OBSERVED_SPECIES.urban_area_observation_count in the Chicago urban area<br>(all observations) | 123294 | 123294 | yes |
| URBAN_LEAST_OBSERVED_SPECIES.observation_count in the Chicago urban area<br>(lowest 50 species observation - including all ties with 1 observation) | 1158 | 1158 | yes |

**Interpretation:** The serving count and measurements are consistent before and after re-running the pipeline without altering any inputs.

### B. Test input and controlled update

**Input table being tested:** seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW

**Test-copy table:** seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.URBAN_RAW_TEST

**Change Data**
The census urban area shapes available through big query were last updated in November 2020, so are the 2010 census boundaries. As a change example, I will update the URBAN_RAW table to include the 2020 census urban area geometry for the city of Chicago. 

The raw 2020 census shapefile for urban areas is available for download through the census website. For this test I downloaded the Corrected 2020 Census Urban Areas shapefile [9 MB]:

[2020 Urban Area Shapefile](https://www.census.gov/geographies/mapping-files/time-series/geo/cartographic-boundary.2020.html#list-tab-1883739534)

This data needed to be transformed into a csv compatible with the BigQuery's Urban Area table. This was done by saving the .zip download to the ../evidence folder and running the python script linked below:

[p3_prepare_2020_urban.py](../python/p3_prepare_2020_urban.py)

After this urban_2020_chicago.csv test boundary file is created, it needs to be loaded into the BIODIVERSITY_PROJECT_TEST data. This schema needs to be created by running this line of SQL: [BIODIVERSITY_PROJECT_TEST schema creation](/sql/p3_checks_change_test.sql#L53)

Follow through the loading steps found in [p3_checks_change_test.sql](../sql/p3_checks_change_test.sql#L41)

**Changed field:** 
seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.URBAN_RAW_TEST urban_area_geom for Chicago
- GEO_ID: 16264

**Before and After Change Values:**

URBAN_AREA_TEST values for Chicago

| stage | version_key | area_m2 | vertices |
|---|---|---|---|
| before | 16264_2010 | 6422250476.5790625 | 55033 |
| after | 16264_2010 | 6143154405.2749586 | 7585 |

Serving: Chicago totals and species-level changes in the least common species list

| stage | observations | species |
|---|---|---|
| before | 123294 | 4019 |
| after | 114374 | 3799 |

**Preliminary Geographic Visuals after Census Boundry Change**

[Chicago Observation and Urban Area Visual with 2020 Census Boundry](../evidence/p3-serving-chicago-2020.pdf)

**Interpretation:** 

Updating the urban geometry for Chicago from the 2010 to the 2020 census was successfully carried through the pipeline. The tables above show that the Chicago boundary changed after update, which impacted the number of observations and species that appeared on the least common list. This change can also be seen in the margin areas of the preliminary geography visual.

One issue that would need to be addressed to achieve correct versioning would be the correct updating of the urban area version_key when new census areas are added. The census year is currently hardcoded as 2010 and I forgot to update to 2020 when I inserted the new urban_area table, so the new 2020 row for Chicago didn't have the expected version key of 16264_2020.


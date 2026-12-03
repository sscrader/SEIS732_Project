-- P3 PART 2 (report check) AND PART 3 (rerun + change trace)
-- Run each numbered block separately, in order, and paste the outputs into the build note.
-- Prerequisites: p2_ingest.sql, p2_curate.sql and p3_serving.sql have been run.
-- UNTESTED draft.

-- ============================================================
-- PART 2. Check one number
-- Serving column: urban_area_observation_count (Chicago row).
-- Rule: Curated FACT rows assigned to the urban area (version_key not NULL), with
-- specieskey, occurrencestatus PRESENT (or NULL), coordinate uncertainty <= 10 km (or NULL),
-- eventdate in 2026, de-duplicated per gbifid.
-- Expected is computed from Raw only (GBIF_RAW + URBAN_RAW), with ST_INTERSECTS and a
-- bounding-box prefilter (the Curated path uses ST_COVEREDBY across all polygons).
-- ============================================================

-- 2a. Observed (Serving)
SELECT urban_area_name, urban_area_observation_count AS observed, species_observed_count
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_LEAST_OBSERVED_SPECIES`
WHERE urban_area_name = 'Chicago, IL--IN';

-- 2b. Expected (upstream)
WITH chi AS (
  SELECT urban_area_geom
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`
  WHERE name = 'Chicago, IL--IN'
),
latest AS (
  SELECT *
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_RAW`
  WHERE eventdate >= TIMESTAMP '2026-01-01' AND eventdate < TIMESTAMP '2027-01-01'
    AND decimallatitude BETWEEN 41.0 AND 42.8 AND decimallongitude BETWEEN -89.0 AND -86.5
  QUALIFY ROW_NUMBER() OVER (PARTITION BY gbifid ORDER BY lastinterpreted DESC) = 1
)
SELECT COUNT(*) AS expected
FROM latest L CROSS JOIN chi
WHERE L.specieskey IS NOT NULL
  AND IFNULL(L.occurrencestatus, 'PRESENT') = 'PRESENT'
  AND (L.coordinateuncertaintyinmeters IS NULL OR L.coordinateuncertaintyinmeters <= 10000)
  AND ST_INTERSECTS(chi.urban_area_geom, ST_GEOGPOINT(L.decimallongitude, L.decimallatitude));

-- Differences are expected to be 0 or tiny (points exactly on the boundary; a point that
-- falls in an overlapping smaller polygon). Explain any larger gap with evidence.

-- ============================================================
-- PART 3a. Same-input rerun
-- Input = the Raw tables as they stand. Re-run p2_ingest.sql only if the public GBIF
-- table's "Last modified" has not changed since the last ingest; otherwise new rows
-- would change the input. Then re-run p2_curate.sql and p3_serving.sql.
-- ============================================================

-- 3a-1. Snapshot Serving before the rerun (JSON strings so nested arrays compare cleanly)
CREATE SCHEMA IF NOT EXISTS `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST`
OPTIONS (location = 'US');

CREATE OR REPLACE TABLE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.SERVING_BASELINE` AS
SELECT geo_id, TO_JSON_STRING(t) AS row_json
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_LEAST_OBSERVED_SPECIES` t;

-- 3a-2. (rerun the pipeline)

-- 3a-3. Compare. Expected: both differences 0 and equal row counts.
SELECT
  (SELECT COUNT(*) FROM (
     SELECT row_json FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.SERVING_BASELINE`
     EXCEPT DISTINCT
     SELECT TO_JSON_STRING(t) FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_LEAST_OBSERVED_SPECIES` t)
  ) AS in_baseline_not_in_rerun,
  (SELECT COUNT(*) FROM (
     SELECT TO_JSON_STRING(t) FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_LEAST_OBSERVED_SPECIES` t
     EXCEPT DISTINCT
     SELECT row_json FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.SERVING_BASELINE`)
  ) AS in_rerun_not_in_baseline,
  (SELECT COUNT(*) FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.SERVING_BASELINE`) AS baseline_rows,
  (SELECT COUNT(*) FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_LEAST_OBSERVED_SPECIES`) AS rerun_rows;

-- ============================================================
-- PART 3b. Introduce the 2020 Chicago boundary as an UPDATE in a test copy
-- Prerequisite: load the 2020 TIGER/Line file into TEST.URBAN_2020_STAGING
-- (see p3_prepare_2020_urban.py).
-- ============================================================

-- 3b-1. Test copy of the input table, plus "before" snapshots
CREATE OR REPLACE TABLE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.URBAN_RAW_TEST` AS
SELECT * FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`;

CREATE OR REPLACE TABLE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.DIM_BEFORE` AS
SELECT version_key, name, ST_AREA(urban_area_geom) AS area_m2, ST_NUMPOINTS(urban_area_geom) AS vertices
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA`
WHERE name = 'Chicago, IL--IN';

CREATE OR REPLACE TABLE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.FACT_BEFORE` AS
SELECT version_key, COUNT(*) AS fact_rows
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE`
WHERE version_key IS NOT NULL
GROUP BY version_key;

CREATE OR REPLACE TABLE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.CHICAGO_LIST_BEFORE` AS
SELECT * FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.V_LEAST_OBSERVED_SPECIES`
WHERE urban_area_name = 'Chicago, IL--IN';

-- 3b-2. Point the downstream SQL at the copy: in p2_curate.sql, change the ONE reference
--   `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`
-- to
--   `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.URBAN_RAW_TEST`
-- (in the DIM_URBAN_AREA source_versions CTE). Do not save it back to the repo.

-- 3b-3. The one-row UPDATE: Chicago's boundary becomes the 2020 delineation.
-- Only the geometry (and the source_file marker) changes; census_year is NOT changed, so
-- the effective-date logic in DIM_URBAN_AREA is untouched.
UPDATE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.URBAN_RAW_TEST` T
SET urban_area_geom = ST_GEOGFROMTEXT(S.geom_wkt, make_valid => TRUE),
    source_file = 'P3 test: census.gov TIGER/Line 2020 urban areas (uac20), Chicago row only'
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.URBAN_2020_STAGING` S
WHERE T.name = 'Chicago, IL--IN' AND S.NAME20 = 'Chicago, IL--IN';

-- 3b-4. Rerun, from the step after the one that loads URBAN_RAW:
--   p2_curate.sql (with the edited reference), then p3_serving.sql. Then record:

-- Curated: Chicago dimension row, before vs after
SELECT 'before' AS stage, version_key, area_m2, vertices
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.DIM_BEFORE`
UNION ALL
SELECT 'after', version_key, ST_AREA(urban_area_geom), ST_NUMPOINTS(urban_area_geom)
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA`
WHERE name = 'Chicago, IL--IN';

-- Curated: fact rows by urban-area version, only where the count changed
-- (neighbouring urban areas can change too, when a point moves into or out of Chicago)
SELECT COALESCE(b.version_key, a.version_key) AS version_key,
       b.fact_rows AS before_rows, a.fact_rows AS after_rows,
       IFNULL(a.fact_rows, 0) - IFNULL(b.fact_rows, 0) AS change
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.FACT_BEFORE` b
FULL OUTER JOIN (
  SELECT version_key, COUNT(*) AS fact_rows
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE`
  WHERE version_key IS NOT NULL GROUP BY version_key) a
  ON a.version_key = b.version_key
WHERE b.fact_rows IS DISTINCT FROM a.fact_rows
ORDER BY ABS(IFNULL(a.fact_rows, 0) - IFNULL(b.fact_rows, 0)) DESC;

-- Serving: Chicago totals and species-level changes in the 50-species list
SELECT 'before' AS stage, MAX(urban_area_observation_count) AS observations, MAX(species_observed_count) AS species
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.CHICAGO_LIST_BEFORE`
UNION ALL
SELECT 'after', MAX(urban_area_observation_count), MAX(species_observed_count)
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.V_LEAST_OBSERVED_SPECIES`
WHERE urban_area_name = 'Chicago, IL--IN';

SELECT COALESCE(b.species_name, a.species_name) AS species_name,
       b.least_observed_rank AS before_rank, a.least_observed_rank AS after_rank,
       b.observation_count AS before_count, a.observation_count AS after_count
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.CHICAGO_LIST_BEFORE` b
FULL OUTER JOIN (
  SELECT * FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.V_LEAST_OBSERVED_SPECIES`
  WHERE urban_area_name = 'Chicago, IL--IN') a
  ON a.specieskey = b.specieskey
WHERE b.observation_count IS DISTINCT FROM a.observation_count
   OR b.least_observed_rank IS DISTINCT FROM a.least_observed_rank
ORDER BY COALESCE(b.least_observed_rank, a.least_observed_rank);

-- Diagnostic: the 2020 Chicago polygon now mixes with 2010 neighbours. P1 assumed urban
-- areas never overlap; P2's fact build resolves an overlap by choosing the smaller polygon.
-- Expected 0 if the vintages do not overlap; otherwise record the overlapping areas.
SELECT D.name AS overlapping_urban_area,
       ST_AREA(ST_INTERSECTION(C.urban_area_geom, D.urban_area_geom)) AS overlap_m2
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA` C
JOIN `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA` D
  ON D.version_key != C.version_key AND ST_INTERSECTS(C.urban_area_geom, D.urban_area_geom)
WHERE C.name = 'Chicago, IL--IN'
ORDER BY overlap_m2 DESC;

-- 3b-5. Restore the original value with UPDATE, then rerun the same steps
UPDATE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.URBAN_RAW_TEST` T
SET urban_area_geom = O.urban_area_geom,
    source_file = O.source_file
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW` O
WHERE T.geo_id = O.geo_id AND T.census_year = O.census_year
  AND T.name = 'Chicago, IL--IN';

-- Rerun p2_curate.sql (edited reference) and p3_serving.sql, then confirm restoration
-- against the baseline from 3a-1. Expected: 0 and 0.
SELECT
  (SELECT COUNT(*) FROM (
     SELECT row_json FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.SERVING_BASELINE`
     EXCEPT DISTINCT
     SELECT TO_JSON_STRING(t) FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_LEAST_OBSERVED_SPECIES` t)
  ) AS missing_after_restore,
  (SELECT COUNT(*) FROM (
     SELECT TO_JSON_STRING(t) FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_LEAST_OBSERVED_SPECIES` t
     EXCEPT DISTINCT
     SELECT row_json FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_TEST.SERVING_BASELINE`)
  ) AS extra_after_restore;

-- 3b-6. Revert the one-line edit in p2_curate.sql (restore the URBAN_RAW reference).
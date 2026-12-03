-- P2 RAW LAYER INGESTION
-- Run first. Creates the Raw/Curated datasets and loads source data.
-- GBIF scope: U.S. occurrences with eventdate >= 2026-06-01.
-- Census vintage is assigned manually below; confirm it matches the source.
-- Re-runnable: existing GBIF IDs and geo_id + census_year pairs are not reinserted.

DECLARE p_gbif_start_date DATE DEFAULT DATE '2026-01-01';
DECLARE p_census_year INT64 DEFAULT 2010;

CREATE SCHEMA IF NOT EXISTS
  `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW`
OPTIONS (location = 'US');

CREATE SCHEMA IF NOT EXISTS
  `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED`
OPTIONS (location = 'US');

-- 1. GBIF_RAW: retain the latest source interpretation per non-NULL GBIF ID.
-- The empty CTAS copies the source schema without loading rows.
CREATE TABLE IF NOT EXISTS
  `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_RAW`
PARTITION BY DATE(eventdate)
CLUSTER BY gbifid
OPTIONS (
  description = 'U.S. GBIF occurrence records with eventdate on or after 2026-06-01; one row per gbifid.'
)
AS
SELECT *
FROM `bigquery-public-data.gbif.occurrences`
WHERE FALSE;

MERGE
  `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_RAW` T
USING (
  SELECT *
  FROM `bigquery-public-data.gbif.occurrences`
  WHERE countrycode = 'US'
    AND gbifid IS NOT NULL
    AND eventdate >= TIMESTAMP(p_gbif_start_date)
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY gbifid
    ORDER BY lastinterpreted DESC
  ) = 1
) S
ON T.gbifid = S.gbifid
WHEN NOT MATCHED THEN INSERT ROW;

-- 2. URBAN_RAW: preserve each geo_id + Census vintage.
-- No staging table is needed because the source is read only once.
CREATE TABLE IF NOT EXISTS
  `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`
AS
SELECT
  S.*,
  CAST(NULL AS INT64) AS census_year,
  CAST(NULL AS TIMESTAMP) AS source_snapshot_at,
  CAST(NULL AS STRING) AS source_file
FROM `bigquery-public-data.geo_us_boundaries.urban_areas` S
WHERE FALSE;

INSERT INTO
  `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`
SELECT
  S.*,
  p_census_year,
  CURRENT_TIMESTAMP(),
  'bigquery-public-data.geo_us_boundaries.urban_areas'
FROM `bigquery-public-data.geo_us_boundaries.urban_areas` S
WHERE NOT EXISTS (
  SELECT 1
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW` T
  WHERE T.geo_id = S.geo_id
    AND T.census_year = p_census_year
);

-- 3. Raw-layer validation
SELECT
  COUNT(*) AS total_rows,
  COUNT(DISTINCT gbifid) AS distinct_gbifids,
  COUNTIF(gbifid IS NULL) AS null_gbifids,
  COUNTIF(countrycode != 'US' OR countrycode IS NULL) AS non_us_or_unknown_records,
  MIN(eventdate) AS earliest_eventdate,
  MAX(eventdate) AS latest_eventdate
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_RAW`;

SELECT
  COUNT(*) AS total_rows,
  COUNT(DISTINCT CONCAT(CAST(geo_id AS STRING), '_', CAST(census_year AS STRING)))
    AS distinct_urban_area_versions,
  COUNTIF(geo_id IS NULL) AS null_geo_ids,
  COUNTIF(urban_area_geom IS NULL) AS null_urban_area_geometries
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`;

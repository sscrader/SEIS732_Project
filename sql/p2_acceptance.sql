-- P2 ACCEPTANCE CHECKS
-- Raw dataset: BIODIVERSITY_PROJECT_RAW
-- Curated dataset: BIODIVERSITY_PROJECT_CURATED

DECLARE p_gbif_start_date DATE DEFAULT DATE '2026-01-01';

-- ------------------------------------------------------------
-- 1. ACCEPTANCE CHECK 1
-- ------------------------------------------------------------

WITH all_country_observations AS (
  SELECT
    gbifid,
    countrycode,
    eventdate,
    decimallatitude,
    decimallongitude
  FROM `bigquery-public-data.gbif.occurrences`
  WHERE eventdate >= TIMESTAMP(p_gbif_start_date)
    AND gbifid IS NOT NULL
    AND decimallatitude BETWEEN -90 AND 90
    AND decimallongitude BETWEEN -180 AND 180
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY gbifid
    ORDER BY lastinterpreted DESC
  ) = 1
), all_country_matches AS (
  SELECT G.gbifid, G.countrycode
  FROM all_country_observations G
  CROSS JOIN
    `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA` U
  WHERE DATE(G.eventdate) >= U.start_date
    AND (U.end_date IS NULL OR DATE(G.eventdate) <= U.end_date)
    AND ST_COVEREDBY(
      ST_GEOGPOINT(G.decimallongitude, G.decimallatitude),
      U.urban_area_geom
    )
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY G.gbifid
    ORDER BY ST_AREA(U.urban_area_geom), U.version_key
  ) = 1
)
SELECT
  (SELECT COUNTIF(version_key IS NOT NULL)
   FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE`)
    AS curated_us_spatial_matches,
  COUNT(DISTINCT gbifid) AS all_country_spatial_matches,
  COUNT(DISTINCT IF(countrycode = 'US', gbifid, NULL)) AS all_query_us_spatial_matches,
  COUNT(DISTINCT IF(countrycode != 'US' OR countrycode IS NULL, gbifid, NULL))
    AS non_us_spatial_matches,
  COUNT(DISTINCT gbifid)
    - (SELECT COUNTIF(version_key IS NOT NULL)
       FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE`)
    AS difference_in_spatial_matches,
  ROUND(
    100 * SAFE_DIVIDE(
      COUNT(DISTINCT IF(countrycode != 'US' OR countrycode IS NULL, gbifid, NULL)),
      COUNT(DISTINCT gbifid)
    ), 2
  ) AS percent_matches_from_non_us_records
FROM all_country_matches;


-- ------------------------------------------------------------
-- 2. ACCEPTANCE CHECK 2
-- ------------------------------------------------------------

SELECT
  DATE_TRUNC(DATE(eventdate), MONTH) AS observation_month,
  COUNT(*) AS occurrence_count,
  COUNT(DISTINCT specieskey) AS distinct_species,
  COUNTIF(specieskey IS NULL) AS missing_specieskey,
  COUNT(DISTINCT datasetkey) AS contributing_datasets,
  COUNT(DISTINCT publishingorgkey) AS contributing_publishers
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE`
WHERE eventdate >= TIMESTAMP(p_gbif_start_date)
  AND version_key IS NOT NULL
GROUP BY observation_month
ORDER BY observation_month;

-- ------------------------------------------------------------
-- 3. EXTRA CHECKS
-- ------------------------------------------------------------

-- Urban-area dimension key uniqueness. Expected: duplicate and NULL counts = 0.
SELECT
  COUNT(*) AS dimension_rows,
  COUNT(DISTINCT version_key) AS distinct_version_keys,
  COUNT(*) - COUNT(DISTINCT version_key) AS duplicate_version_key_rows,
  COUNTIF(version_key IS NULL) AS null_version_keys
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA`;

-- Fact-to-dimension join cardinality. Expected: fact rows = joined rows.
WITH matched_facts AS (
  SELECT gbifid, version_key
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE`
  WHERE version_key IS NOT NULL
), joined_facts AS (
  SELECT F.gbifid
  FROM matched_facts F
  JOIN `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA` U
    USING (version_key)
)
SELECT
  (SELECT COUNT(*) FROM matched_facts) AS matched_fact_rows,
  (SELECT COUNT(*) FROM joined_facts) AS joined_rows,
  (SELECT COUNT(DISTINCT gbifid) FROM matched_facts) AS distinct_matched_gbifids,
  (SELECT COUNT(*) FROM matched_facts) - (SELECT COUNT(*) FROM joined_facts)
    AS fact_minus_joined_rows;

-- Fact grain and unmatched spatial assignments.
SELECT
  COUNT(*) AS fact_rows,
  COUNT(DISTINCT gbifid) AS distinct_gbifids,
  COUNTIF(gbifid IS NULL) AS null_gbifids,
  COUNTIF(version_key IS NOT NULL) AS assigned_to_urban_area,
  COUNTIF(version_key IS NULL) AS not_assigned_to_urban_area,
  COUNTIF(decimallatitude IS NULL OR decimallongitude IS NULL) AS missing_coordinates,
  COUNTIF(
    decimallatitude IS NOT NULL AND decimallongitude IS NOT NULL
    AND (decimallatitude NOT BETWEEN -90 AND 90
      OR decimallongitude NOT BETWEEN -180 AND 180)
  ) AS invalid_coordinates,
  COUNTIF(eventdate IS NULL) AS missing_eventdate,
  COUNTIF(specieskey IS NULL) AS missing_specieskey,
  MIN(eventdate) AS earliest_eventdate,
  MAX(eventdate) AS latest_eventdate
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE`;

-- Foreign-key and date-dimension checks. Expected: both unmatched counts = 0.
SELECT
  COUNTIF(F.version_key IS NOT NULL AND U.version_key IS NULL)
    AS unmatched_nonnull_version_keys,
  COUNTIF(F.eventdate IS NOT NULL AND D.date_key IS NULL) AS unmatched_date_keys
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE` F
LEFT JOIN `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA` U
  ON F.version_key = U.version_key
LEFT JOIN `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_DATE` D
  ON DATE(F.eventdate) = D.date_key
WHERE F.version_key IS NOT NULL OR F.eventdate IS NOT NULL;

-- Raw-to-Curated reconciliation for the same eventdate scope.
SELECT
  (SELECT COUNT(*)
   FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_RAW`
   WHERE eventdate >= TIMESTAMP(p_gbif_start_date)) AS raw_rows,
  (SELECT COUNT(*)
   FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE`)
    AS curated_rows,
  (SELECT COUNT(DISTINCT gbifid)
   FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_RAW`
   WHERE eventdate >= TIMESTAMP(p_gbif_start_date)) AS raw_distinct_gbifids,
  (SELECT COUNT(DISTINCT gbifid)
   FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE`)
    AS curated_distinct_gbifids;

-- Optional descriptive profiles retained from the original acceptance script.
SELECT
  basisofrecord,
  COUNT(*) AS occurrence_count,
  COUNT(DISTINCT gbifid) AS unique_occurrences,
  COUNT(DISTINCT specieskey) AS distinct_species,
  COUNTIF(specieskey IS NULL) AS missing_specieskey
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE`
WHERE eventdate >= TIMESTAMP(p_gbif_start_date)
GROUP BY basisofrecord
ORDER BY occurrence_count DESC;

SELECT
  institutioncode,
  COUNT(*) AS occurrence_count,
  COUNT(DISTINCT specieskey) AS distinct_species,
  COUNTIF(specieskey IS NULL) AS missing_specieskey,
  ROUND(100 * SAFE_DIVIDE(COUNT(*), SUM(COUNT(*)) OVER ()), 2)
    AS percent_of_occurrences
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE`
WHERE eventdate >= TIMESTAMP(p_gbif_start_date)
GROUP BY institutioncode
ORDER BY occurrence_count DESC
LIMIT 20;

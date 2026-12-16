-- P2 CURATED LAYER
-- Run after p2_ingest.sql.
DECLARE p_start_date DATE DEFAULT DATE '2016-01-01';
DECLARE p_max_uncertainty_m FLOAT64 DEFAULT 10000;   -- countable rule, unchanged from P3

-- ------------------------------------------------------------
-- 1. REF_CENSUS_VINTAGE
-- The Census source files carry no effective dates, so the window is set here by rule:
--   valid_from = January 1 of the Census year; valid_to = the day before the next vintage.
-- So an observation on 2019-12-31 is matched to 2010 boundaries and one on 2020-01-01 to
-- 2020 boundaries, which lines up with year-based date filters on the map.
-- ------------------------------------------------------------
CREATE OR REPLACE TABLE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.REF_CENSUS_VINTAGE`
OPTIONS (description = 'Hardcoded validity window per Census urban-area vintage.')
AS
SELECT * FROM UNNEST([
  STRUCT(
    2010 AS census_vintage,
    DATE '2010-04-01' AS census_reference_date,
    DATE '2012-03-27' AS published_date,
    DATE '2010-01-01' AS valid_from,
    DATE '2019-12-31' AS valid_to,
    'bigquery-public-data.geo_us_boundaries.urban_areas (2010 delineation)' AS source,
    'Urbanized Areas and Urban Clusters, 2010 criteria' AS notes),
  STRUCT(
    2020, DATE '2020-04-01', DATE '2022-12-29', DATE '2020-01-01', DATE '9999-12-31',
    'census.gov cb_2020_us_ua20_corrected_500k',
    'Single Urban Area type, 2020 criteria (5,000 people or 2,000 housing units)')
]);

-- ------------------------------------------------------------
-- 2. DIM_URBAN_AREA 
-- ------------------------------------------------------------
CREATE OR REPLACE TABLE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA`
CLUSTER BY census_vintage, geo_id
AS
WITH src AS (
  SELECT
    CAST(geo_id AS STRING) AS geo_id,
    SAFE_CAST(census_year AS INT64) AS census_vintage,
    CAST(urban_area_code AS STRING) AS urban_area_code,
    CAST(name AS STRING) AS name,
    CAST(type AS STRING) AS type,
    SAFE_CAST(area_land_meters AS FLOAT64) AS area_land_meters,
    SAFE_CAST(area_water_meters AS FLOAT64) AS area_water_meters,
    internal_point_geom,
    urban_area_geom
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`
  WHERE geo_id IS NOT NULL AND census_year IS NOT NULL AND urban_area_geom IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (PARTITION BY geo_id, census_year ORDER BY source_snapshot_at DESC) = 1
)
SELECT
  S.geo_id,
  CONCAT(S.geo_id, '_', CAST(S.census_vintage AS STRING)) AS version_key,
  S.census_vintage,
  CAST(S.census_vintage AS STRING) AS census_year,        
  V.valid_from,
  V.valid_to,
  V.valid_from AS start_date,                               
  IF(V.valid_to = DATE '9999-12-31', NULL, V.valid_to) AS end_date, 
  V.valid_to = DATE '9999-12-31' AS is_current,
  S.urban_area_code,
  S.name,
  S.type,
  S.area_land_meters,
  S.area_water_meters,
  ST_AREA(S.urban_area_geom) AS area_m2,
  S.internal_point_geom,
  S.urban_area_geom
FROM src S
JOIN `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.REF_CENSUS_VINTAGE` V
  ON V.census_vintage = S.census_vintage;  

-- ------------------------------------------------------------
-- 3. DIM_DATE: 2016-01-01 through today 
-- ------------------------------------------------------------
CREATE OR REPLACE TABLE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_DATE`
AS
SELECT
  d AS date_key,
  EXTRACT(YEAR FROM d) AS year,
  EXTRACT(QUARTER FROM d) AS quarter,
  EXTRACT(MONTH FROM d) AS month,
  FORMAT_DATE('%B', d) AS month_name,
  EXTRACT(DAY FROM d) AS day,
  EXTRACT(DAYOFWEEK FROM d) AS day_of_week,
  V.census_vintage AS boundary_vintage    
FROM UNNEST(GENERATE_DATE_ARRAY(p_start_date, CURRENT_DATE())) AS d
LEFT JOIN `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.REF_CENSUS_VINTAGE` V
  ON d BETWEEN V.valid_from AND V.valid_to;

-- ------------------------------------------------------------
-- 4. DIM_TAXON: one row per taxonkey, latest interpretation wins.
-- ------------------------------------------------------------
CREATE OR REPLACE TABLE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_TAXON`
CLUSTER BY kingdom, class, family
AS
SELECT
  taxonkey, specieskey, kingdom, phylum, class, `order`, family, genus, species,
  infraspecificepithet, taxonrank, scientificname
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_INAT_RAW`
WHERE taxonkey IS NOT NULL
QUALIFY ROW_NUMBER() OVER (PARTITION BY taxonkey ORDER BY lastinterpreted DESC) = 1;

-- ------------------------------------------------------------
-- 5. OBS_URBAN_MATCH: date-aware spatial assignment, one vintage at a time.
-- Why a loop: each pass joins ONLY the observations dated inside that vintage's window
-- (partition pruning on GBIF_INAT_RAW) to ONLY that vintage's polygons. Each pass is a plain
-- two-table ST_INTERSECTS join, which BigQuery runs as an indexed spatial join instead of
-- testing every point against every polygon. An observation can never be compared with a
-- boundary from the wrong census, and the 2010 and 2020 polygons never compete.
-- Only gbifid, event_date and the two coordinates are read here.
-- The smallest-polygon tiebreak is kept as a guard; within one vintage urban areas should
-- not overlap 
-- ------------------------------------------------------------
CREATE OR REPLACE TABLE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.OBS_URBAN_MATCH`
PARTITION BY DATE_TRUNC(event_date, MONTH)
CLUSTER BY gbifid
AS
SELECT gbifid, event_date, CAST(NULL AS STRING) AS version_key, CAST(NULL AS INT64) AS census_vintage
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_INAT_RAW`
WHERE FALSE;

FOR v IN (
  SELECT census_vintage, GREATEST(valid_from, p_start_date) AS window_start, valid_to AS window_end
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.REF_CENSUS_VINTAGE`
  WHERE valid_to >= p_start_date
  ORDER BY census_vintage
)
DO
  INSERT INTO `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.OBS_URBAN_MATCH`
    (gbifid, event_date, version_key, census_vintage)
  WITH pts AS (
    SELECT gbifid, event_date, ST_GEOGPOINT(decimallongitude, decimallatitude) AS pt
    FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_INAT_RAW`
    WHERE event_date BETWEEN v.window_start AND v.window_end
      AND decimallatitude BETWEEN -90 AND 90
      AND decimallongitude BETWEEN -180 AND 180
  ),
  polys AS (
    SELECT version_key, census_vintage, area_m2, urban_area_geom
    FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA`
    WHERE census_vintage = v.census_vintage
  )
  SELECT P.gbifid, P.event_date, U.version_key, U.census_vintage
  FROM pts P
  JOIN polys U
    ON ST_INTERSECTS(P.pt, U.urban_area_geom)
  QUALIFY ROW_NUMBER() OVER (PARTITION BY P.gbifid ORDER BY U.area_m2, U.version_key) = 1;
END FOR;

-- ------------------------------------------------------------
-- 6. FACT_INAT_OBSERVATION
-- Grain: one row per gbifid (iNaturalist Research-grade, U.S., event_date >= 2016-01-01).
-- version_key / geo_id are NULL when the point is outside every urban area of the vintage
-- that applies on its date. is_countable carries the P3 "countable observation" rule so
-- Serving does not have to repeat it.
-- Taxonomy is kept on the fact (denormalized) so map tools can filter without a join.
-- Partitioned by month and clustered by urban area then taxon
-- ------------------------------------------------------------
CREATE OR REPLACE TABLE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_INAT_OBSERVATION`
PARTITION BY DATE_TRUNC(event_date, MONTH)
CLUSTER BY geo_id, family, genus, specieskey
OPTIONS (description = 'iNaturalist Research-grade U.S. observations since 2016 with date-correct urban-area version.')
AS
SELECT
  R.gbifid,
  M.version_key,
  D.geo_id,
  M.census_vintage,
  R.event_date,
  R.eventdate,
  R.catalognumber AS inat_observation_id,
  R.occurrenceid AS occurrence_url,
  R.taxonkey, R.specieskey, R.kingdom, R.phylum, R.class, R.`order`, R.family, R.genus,
  R.species, R.taxonrank, R.scientificname,
  R.stateprovince,
  R.decimallatitude, R.decimallongitude, R.coordinateuncertaintyinmeters,
  R.basisofrecord, R.occurrencestatus, R.individualcount, R.license, R.lastinterpreted,
  (
    M.version_key IS NOT NULL
    AND R.specieskey IS NOT NULL
    AND IFNULL(R.occurrencestatus, 'PRESENT') = 'PRESENT'
    AND (R.coordinateuncertaintyinmeters IS NULL
         OR R.coordinateuncertaintyinmeters <= p_max_uncertainty_m)
  ) AS is_countable
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_INAT_RAW` R
LEFT JOIN `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.OBS_URBAN_MATCH` M
  USING (gbifid)
LEFT JOIN (
  SELECT version_key, geo_id
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA`
) D USING (version_key)
WHERE R.event_date >= p_start_date;

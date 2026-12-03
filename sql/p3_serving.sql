-- P3 SERVING LAYER 
-- Run after p2_curate.sql. Reads Curated only; no P2 object is modified.

CREATE SCHEMA IF NOT EXISTS `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING`
OPTIONS (location = 'US');

-- 1. CURATED.V_URBAN_OBSERVATION (view): the "countable urban observation" rule.
-- A Curated fact row counts when it is assigned to an urban area (version_key not NULL),
-- has a specieskey, is not an ABSENT record, and has coordinate uncertainty <= 10 km
-- The dimension is de-duplicated on version_key as a guard: a duplicated dimension row
-- would double-count every observation in that urban area.
CREATE OR REPLACE VIEW
  `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.V_URBAN_OBSERVATION`
AS
WITH dim AS (
  SELECT version_key, geo_id, name
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA`
  QUALIFY ROW_NUMBER() OVER (PARTITION BY version_key ORDER BY geo_id) = 1
)
SELECT
  F.gbifid,
  F.version_key,
  D.geo_id,
  D.name AS urban_area_name,
  F.specieskey,
  F.species,
  F.kingdom,
  F.class,
  F.datasetkey,
  DATE(F.eventdate) AS event_date,
  DATE_TRUNC(DATE(F.eventdate), MONTH) AS event_month,
  F.decimallatitude,
  F.decimallongitude
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE` F
JOIN dim D USING (version_key)
WHERE F.specieskey IS NOT NULL
  AND IFNULL(F.occurrencestatus, 'PRESENT') = 'PRESENT'
  AND (F.coordinateuncertaintyinmeters IS NULL OR F.coordinateuncertaintyinmeters <= 10000)
  AND F.decimallatitude BETWEEN -90 AND 90
  AND F.decimallongitude BETWEEN -180 AND 180;

-- 2. SERVING.URBAN_LEAST_OBSERVED_SPECIES (nested table)
DECLARE p_year INT64 DEFAULT 2026;
DECLARE p_top_n INT64 DEFAULT 50;   -- rank cutoff; ties at or inside the cutoff are all kept

CREATE OR REPLACE TABLE
  `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_LEAST_OBSERVED_SPECIES`
CLUSTER BY geo_id
AS
WITH monthly AS (
  SELECT
    geo_id,
    MIN(urban_area_name) AS urban_area_name,
    specieskey,
    MIN(species) AS species_name,
    MIN(kingdom) AS kingdom,
    MIN(class) AS class,
    event_month,
    COUNT(*) AS observation_count
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.V_URBAN_OBSERVATION`
  WHERE event_date >= DATE(p_year, 1, 1) AND event_date < DATE(p_year + 1, 1, 1)
  GROUP BY geo_id, specieskey, event_month
),
species_year AS (
  SELECT
    geo_id,
    MIN(urban_area_name) AS urban_area_name,
    specieskey,
    MIN(species_name) AS species_name,
    MIN(kingdom) AS kingdom,
    MIN(class) AS class,
    SUM(observation_count) AS observation_count,
    ARRAY_AGG(STRUCT(event_month AS observation_month, observation_count AS observation_count)
              ORDER BY event_month) AS monthly_counts
  FROM monthly
  GROUP BY geo_id, specieskey
),
ranked AS (
  SELECT
    *,
    RANK() OVER (PARTITION BY geo_id ORDER BY observation_count) AS least_observed_rank,
    COUNT(*) OVER (PARTITION BY geo_id, observation_count) AS species_tied_at_count,
    COUNT(*) OVER (PARTITION BY geo_id) AS species_observed_count,
    SUM(observation_count) OVER (PARTITION BY geo_id) AS urban_area_observation_count
  FROM species_year
),
coverage AS (
  SELECT MAX(event_date) AS data_through_date
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.V_URBAN_OBSERVATION`
  WHERE event_date >= DATE(p_year, 1, 1) AND event_date < DATE(p_year + 1, 1, 1)
)
SELECT
  R.geo_id,
  MIN(R.urban_area_name) AS urban_area_name,
  p_year AS observation_year,
  MAX(R.urban_area_observation_count) AS urban_area_observation_count,
  MAX(R.species_observed_count) AS species_observed_count,
  ANY_VALUE(C.data_through_date) AS data_through_date,
  ARRAY_AGG(
    STRUCT(
      R.least_observed_rank AS least_observed_rank,
      R.specieskey AS specieskey,
      R.species_name AS species_name,
      R.kingdom AS kingdom,
      R.class AS class,
      R.observation_count AS observation_count,
      R.species_tied_at_count AS species_tied_at_count,
      R.monthly_counts AS monthly_counts
    )
    ORDER BY R.least_observed_rank, R.species_name, R.specieskey
  ) AS least_observed_species
FROM ranked R
CROSS JOIN coverage C
WHERE R.least_observed_rank <= p_top_n
GROUP BY R.geo_id;

-- 3. Flat views for Looker Studio 

-- 3a. One row per urban area x least-observed species (for the table)
CREATE OR REPLACE VIEW
  `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.V_LEAST_OBSERVED_SPECIES`
AS
SELECT
  T.geo_id, T.urban_area_name, T.observation_year,
  T.urban_area_observation_count, T.species_observed_count, T.data_through_date,
  S.least_observed_rank, S.specieskey, S.species_name, S.kingdom, S.class,
  S.observation_count, S.species_tied_at_count
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_LEAST_OBSERVED_SPECIES` T,
     UNNEST(T.least_observed_species) AS S;

-- 3b. Observation points of the listed species. Coordinates are snapped to a 0.01 degree
-- grid (~1 km): rare species are the most likely to be sensitive (see P1 stewardship note).
CREATE OR REPLACE VIEW
  `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.V_LEAST_OBSERVED_POINTS`
AS
SELECT
  O.gbifid, O.geo_id, O.urban_area_name, O.specieskey, O.species AS species_name,
  S.kingdom, S.class,
  S.least_observed_rank, S.observation_count AS species_observation_count,
  O.event_date, O.event_month,
  ST_SNAPTOGRID(ST_GEOGPOINT(O.decimallongitude, O.decimallatitude), 0.01) AS observation_point
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.V_URBAN_OBSERVATION` O
JOIN `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.V_LEAST_OBSERVED_SPECIES` S
  ON O.geo_id = S.geo_id AND O.specieskey = S.specieskey
WHERE O.event_date >= DATE '2026-01-01' AND O.event_date < DATE '2027-01-01';

-- 3c. Boundary polygons (simplified to 100 m for display; filter to one urban area in Looker,
-- default Chicago, IL--IN, to stay under the map's polygon-vertex limit).
CREATE OR REPLACE VIEW
  `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.V_URBAN_BOUNDARY`
AS
SELECT geo_id, name AS urban_area_name, ST_SIMPLIFY(urban_area_geom, 100) AS urban_area_geom_display
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA`
WHERE geo_id IN (SELECT geo_id FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_LEAST_OBSERVED_SPECIES`)
QUALIFY ROW_NUMBER() OVER (PARTITION BY version_key ORDER BY geo_id) = 1;

-- 4. Example outputs for Chicago, 2026
-- 4a. Species with a count of 1 by Kingdom and Class
SELECT kingdom, class, COUNT(*) AS species_at_rank_1
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.V_LEAST_OBSERVED_SPECIES`
WHERE urban_area_name = 'Chicago, IL--IN' AND least_observed_rank = 1
GROUP BY kingdom, class
ORDER BY species_at_rank_1 DESC;

-- 4b. The listed species
SELECT least_observed_rank, species_name, kingdom, class, observation_count,
       species_tied_at_count, urban_area_observation_count, species_observed_count
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.V_LEAST_OBSERVED_SPECIES`
WHERE urban_area_name = 'Chicago, IL--IN'
ORDER BY least_observed_rank, species_name;
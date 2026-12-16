-- P4 CHECKS
-- Run after p3_serving.sql. Every query reads Curated/Serving tables only

-- 1. Grain: one fact row per gbifid, and Raw -> Curated row counts match.
SELECT
  (SELECT COUNT(*) FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_INAT_RAW`) AS raw_rows,
  COUNT(*) AS fact_rows,
  COUNT(DISTINCT gbifid) AS fact_distinct_gbifids,               -- expect = fact_rows = raw_rows
  COUNTIF(version_key IS NOT NULL) AS assigned_to_urban_area,
  COUNTIF(is_countable) AS countable_urban_observations
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_INAT_OBSERVATION`;

-- 2. Bridge never matched one observation twice (expect 0 rows).
SELECT gbifid, COUNT(*) AS matches
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.OBS_URBAN_MATCH`
GROUP BY gbifid
HAVING COUNT(*) > 1;

-- 3. Date-correct versioning: every assigned observation falls inside its version's
--    valid_from / valid_to window (expect wrong_vintage = 0).
SELECT
  F.census_vintage,
  COUNT(*) AS assigned_rows,
  COUNTIF(F.event_date NOT BETWEEN D.valid_from AND D.valid_to) AS wrong_vintage,
  MIN(F.event_date) AS first_date,
  MAX(F.event_date) AS last_date
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_INAT_OBSERVATION` F
JOIN `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA` D USING (version_key)
GROUP BY F.census_vintage
ORDER BY F.census_vintage;

-- 4. Urban areas do not overlap within one vintage (expect 0 rows; P1 assumption).
SELECT A.census_vintage, A.name AS area_a, B.name AS area_b,
       ST_AREA(ST_INTERSECTION(A.urban_area_geom, B.urban_area_geom)) AS overlap_m2
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA` A
JOIN `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.DIM_URBAN_AREA` B
  ON A.census_vintage = B.census_vintage
 AND A.version_key < B.version_key
 AND ST_INTERSECTS(A.urban_area_geom, B.urban_area_geom)
WHERE ST_AREA(ST_INTERSECTION(A.urban_area_geom, B.urban_area_geom)) > 1   -- ignore shared edges
ORDER BY overlap_m2 DESC
LIMIT 50;

-- 5. Boundary change demo: Chicago, 2019 vs 2020 (version and observation counts switch).
SELECT
  EXTRACT(YEAR FROM event_date) AS year,
  version_key,
  COUNT(*) AS countable_observations,
  COUNT(DISTINCT specieskey) AS species
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_OBSERVATION_POINT`
WHERE geo_id = '16264'
  AND event_date BETWEEN DATE '2019-01-01' AND DATE '2020-12-31'
GROUP BY year, version_key
ORDER BY year;

-- 6. Serving reconciles to Curated (expect all three equal).
SELECT
  (SELECT COUNTIF(is_countable)
   FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED.FACT_INAT_OBSERVATION`) AS curated_countable,
  (SELECT COUNT(*)
   FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_OBSERVATION_POINT`) AS serving_points,
  (SELECT SUM(observation_count)
   FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_SPECIES_DAILY`) AS serving_daily_sum;

-- 7. Map-limit check: largest simplified boundary (Looker Studio caps a map near 1M vertices).
SELECT urban_area_name, census_vintage, boundary_vertices
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_BOUNDARY_VERSION`
ORDER BY boundary_vertices DESC
LIMIT 10;

-- 8. Cost record: bytes billed by each P4 job in the last day (for the docs).
SELECT creation_time, statement_type,
       ROUND(total_bytes_billed / POW(1024, 3), 2) AS gb_billed,
       LEFT(query, 80) AS query_start
FROM `seis-732-urban-biodiversity`.`region-us`.INFORMATION_SCHEMA.JOBS_BY_USER
WHERE creation_time > TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 1 DAY)
  AND total_bytes_billed > 0
ORDER BY creation_time;

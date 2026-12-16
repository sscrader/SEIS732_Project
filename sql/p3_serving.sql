-- URBAN_MAP_FEATURE
-- One row per observation point plus one boundary row per urban area per month with
-- observations, so the map, table and filters share one source. Partitioned by month.
-- ------------------------------------------------------------
CREATE OR REPLACE TABLE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_MAP_FEATURE`
PARTITION BY month_start
CLUSTER BY urban_area_name, feature_type
AS
WITH pts AS (
  SELECT
    CONCAT('Observation-', CAST(gbifid AS STRING)) AS feature_id,
    urban_area_name,
    DATE_TRUNC(event_date, MONTH) AS month_start,
    event_year,
    EXTRACT(MONTH FROM event_date) AS event_month,
    'Observation' AS feature_type,
    observation_point AS geom,
    CAST(gbifid AS STRING) AS gbifid,
    scientificname, species, genus, family, `order`, class,
    census_vintage,
    version_key,
    event_date
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_OBSERVATION_POINT`
),
months AS (
  SELECT DISTINCT urban_area_name, month_start, event_year, event_month, version_key
  FROM pts
)
SELECT * FROM pts
UNION ALL
SELECT
  CONCAT('Urban boundary-', CAST(m.version_key AS STRING), '-', FORMAT_DATE('%Y-%m', m.month_start)),
  m.urban_area_name,
  m.month_start,
  m.event_year,
  m.event_month,
  'Urban boundary',
  b.boundary_geom,
  NULL, NULL, NULL, NULL, NULL, NULL, NULL,
  b.census_vintage,
  m.version_key,
  CAST(NULL AS DATE)
FROM months m
JOIN `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_SERVING.URBAN_BOUNDARY_VERSION` b
  USING (version_key);
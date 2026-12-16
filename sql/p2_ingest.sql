-- P2 RAW LAYER INGESTION

DECLARE p_start_date DATE DEFAULT DATE '2016-01-01';
DECLARE p_inat_dataset STRING DEFAULT '50c9509d-22c7-4a22-a47d-8c48425ef4a7';
DECLARE p_run_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP();
DECLARE p_rows_affected INT64;

CREATE SCHEMA IF NOT EXISTS `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW`
OPTIONS (location = 'US');

CREATE SCHEMA IF NOT EXISTS `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_CURATED`
OPTIONS (location = 'US');

-- ------------------------------------------------------------
-- 1. LOAD_LOG: one row per load step (P2/P3 follow-up item)
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.LOAD_LOG` (
  run_at          TIMESTAMP OPTIONS (description = 'Script start time'),
  table_name      STRING    OPTIONS (description = 'Table that was loaded'),
  step            STRING    OPTIONS (description = 'Load step name'),
  rows_affected   INT64     OPTIONS (description = 'Rows inserted or updated by the step'),
  table_row_count INT64     OPTIONS (description = 'Rows in the table after the step'),
  source_object   STRING    OPTIONS (description = 'Source table or file'),
  notes           STRING
);

-- ------------------------------------------------------------
-- 2. GBIF_INAT_RAW
-- Grain: one row per gbifid (latest lastinterpreted wins).
-- Partitioned by month of event_date (about 130 partitions for 2016+), so every
-- downstream step that filters by date reads only the months it needs.
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_INAT_RAW`
PARTITION BY DATE_TRUNC(event_date, MONTH)
CLUSTER BY specieskey, gbifid
OPTIONS (
  description = 'iNaturalist Research-grade U.S. observations from GBIF, eventdate >= 2016-01-01; one row per gbifid.',
  require_partition_filter = FALSE
)
AS
SELECT
  gbifid, datasetkey, occurrenceid, catalognumber,
  taxonkey, specieskey, kingdom, phylum, class, `order`, family, genus, species,
  infraspecificepithet, taxonrank, scientificname,
  countrycode, stateprovince,
  decimallatitude, decimallongitude, coordinateuncertaintyinmeters,
  eventdate, DATE(eventdate) AS event_date,
  basisofrecord, occurrencestatus, individualcount,
  license, lastinterpreted
FROM `bigquery-public-data.gbif.occurrences`
WHERE FALSE;   


MERGE `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_INAT_RAW` T
USING (
  SELECT
    gbifid, datasetkey, occurrenceid, catalognumber,
    taxonkey, specieskey, kingdom, phylum, class, `order`, family, genus, species,
    infraspecificepithet, taxonrank, scientificname,
    countrycode, stateprovince,
    decimallatitude, decimallongitude, coordinateuncertaintyinmeters,
    eventdate, DATE(eventdate) AS event_date,
    basisofrecord, occurrencestatus, individualcount,
    license, lastinterpreted
  FROM `bigquery-public-data.gbif.occurrences`
  WHERE datasetkey = p_inat_dataset
    AND countrycode = 'US'
    AND eventdate >= TIMESTAMP(p_start_date)
    AND gbifid IS NOT NULL
  QUALIFY ROW_NUMBER() OVER (
    PARTITION BY gbifid
    ORDER BY lastinterpreted DESC, eventdate DESC   
  ) = 1
) S
ON T.gbifid = S.gbifid
WHEN MATCHED AND S.lastinterpreted > T.lastinterpreted THEN UPDATE SET
  datasetkey = S.datasetkey, occurrenceid = S.occurrenceid, catalognumber = S.catalognumber,
  taxonkey = S.taxonkey, specieskey = S.specieskey, kingdom = S.kingdom, phylum = S.phylum,
  class = S.class, `order` = S.`order`, family = S.family, genus = S.genus, species = S.species,
  infraspecificepithet = S.infraspecificepithet, taxonrank = S.taxonrank,
  scientificname = S.scientificname, countrycode = S.countrycode,
  stateprovince = S.stateprovince, decimallatitude = S.decimallatitude,
  decimallongitude = S.decimallongitude,
  coordinateuncertaintyinmeters = S.coordinateuncertaintyinmeters,
  eventdate = S.eventdate, event_date = S.event_date, basisofrecord = S.basisofrecord,
  occurrencestatus = S.occurrencestatus, individualcount = S.individualcount,
  license = S.license, lastinterpreted = S.lastinterpreted
WHEN NOT MATCHED THEN INSERT ROW;

SET p_rows_affected = @@row_count;

INSERT INTO `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.LOAD_LOG`
SELECT p_run_at, 'GBIF_INAT_RAW', 'merge_from_source', p_rows_affected,
       (SELECT COUNT(*) FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_INAT_RAW`),
       'bigquery-public-data.gbif.occurrences',
       CONCAT('datasetkey=', p_inat_dataset, '; countrycode=US; eventdate>=', CAST(p_start_date AS STRING));

-- ------------------------------------------------------------
-- 3. URBAN_RAW, 2010 vintage
-- The BigQuery public table holds the 2010 Census delineation (last updated 2019).
-- Rows already present for geo_id + 2010 are skipped.
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`
AS
SELECT
  S.*,
  CAST(NULL AS INT64) AS census_year,
  CAST(NULL AS TIMESTAMP) AS source_snapshot_at,
  CAST(NULL AS STRING) AS source_file
FROM `bigquery-public-data.geo_us_boundaries.urban_areas` S
WHERE FALSE;

INSERT INTO `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`
SELECT S.*, 2010, p_run_at, 'bigquery-public-data.geo_us_boundaries.urban_areas'
FROM `bigquery-public-data.geo_us_boundaries.urban_areas` S
WHERE NOT EXISTS (
  SELECT 1 FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW` T
  WHERE T.geo_id = S.geo_id AND T.census_year = 2010
);

SET p_rows_affected = @@row_count;
INSERT INTO `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.LOAD_LOG`
SELECT p_run_at, 'URBAN_RAW', 'insert_2010_vintage', p_rows_affected,
       (SELECT COUNT(*) FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`),
       'bigquery-public-data.geo_us_boundaries.urban_areas', 'census_year hardcoded to 2010';

-- ------------------------------------------------------------
-- 4. URBAN_RAW, 2020 vintage
-- Prerequisite (manual, one time): upload urban_2020_all.csv, made by
-- python/p4_prepare_2020_urban.py from evidence/cb_2020_us_ua20_corrected_500k.zip,
-- to RAW.URBAN_2020_STAGING (BigQuery console > Create table > Upload > CSV,
-- header row = 1, schema:
--   GEOID20:STRING,NAME20:STRING,geom_wkt:STRING
--
-- census_year is set to 2020 here, so the version key becomes geo_id_2020
-- planar => TRUE: Census shapefile edges are straight lines in longitude/latitude.
-- make_valid => TRUE repairs any small ring problems instead of failing the load.
-- The file is NAD83; the shift to WGS84 is around a metre, well inside GBIF uncertainty.
-- ------------------------------------------------------------
INSERT INTO `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`
  (geo_id, urban_area_code, name, area_land_meters, area_water_meters,
   internal_point_geom, urban_area_geom, census_year, source_snapshot_at, source_file)
WITH s AS (
  SELECT
    GEOID20, UACE20, NAME20, ALAND20, AWATER20,
    ST_GEOGFROMTEXT(geom_wkt, planar => TRUE, make_valid => TRUE) AS geom
  FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_2020_STAGING`
)
SELECT
  GEOID20, UACE20, NAME20, ALAND20, AWATER20,
  ST_CENTROID(geom),   
  geom, 2020, p_run_at,
  'census.gov cb_2020_us_ua20_corrected_500k (2020 Census urban areas, corrected)'
FROM s
WHERE NOT EXISTS (
  SELECT 1 FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW` T
  WHERE T.geo_id = s.GEOID20 AND T.census_year = 2020
);

SET p_rows_affected = @@row_count;
INSERT INTO `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.LOAD_LOG`
SELECT p_run_at, 'URBAN_RAW', 'insert_2020_vintage', p_rows_affected,
       (SELECT COUNT(*) FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`),
       'RAW.URBAN_2020_STAGING', 'census_year hardcoded to 2020';

-- ------------------------------------------------------------
-- 5. Raw validation (reads only small columns of the new tables)
-- ------------------------------------------------------------
SELECT
  COUNT(*) AS total_rows,
  COUNT(DISTINCT gbifid) AS distinct_gbifids,
  COUNTIF(datasetkey != p_inat_dataset) AS non_inat_rows,         
  COUNTIF(countrycode != 'US' OR countrycode IS NULL) AS non_us_rows, 
  MIN(event_date) AS earliest_event_date,                          
  MAX(event_date) AS latest_event_date
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.GBIF_INAT_RAW`;

SELECT census_year, COUNT(*) AS urban_areas, COUNT(DISTINCT geo_id) AS distinct_geo_ids,
       COUNTIF(urban_area_geom IS NULL) AS null_geometries
FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.URBAN_RAW`
GROUP BY census_year
ORDER BY census_year;

SELECT * FROM `seis-732-urban-biodiversity.BIODIVERSITY_PROJECT_RAW.LOAD_LOG`
WHERE run_at = p_run_at;

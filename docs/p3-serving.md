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

  Comparison                              Initial run   Same-input rerun Match?
  ------------------------------------- ------------- ------------------ --------------
  Serving row count                         \[Value\]          \[Value\] \[Yes / No\]
  Selected measure                          \[Value\]          \[Value\] \[Yes / No\]
  \[Additional key value, if useful\]       \[Value\]          \[Value\] \[Yes / No\]


**Interpretation:** \[State whether the rerun produced the same Serving
rows and values. Explain any differences.\]

### B. Test input and controlled update

**Input table being tested:** `[BigQuery table identifier]`

**Test-copy table:** `[BigQuery test-copy identifier]`

**Changed field:** `[column_name]`

**Selected row / record identifier:**
`[primary key or identifying condition]`

**Original value:** `[Value]`

**Test value:** `[Value]`

**Why this value was selected:** \[Explain why this value affects the
Serving output and is suitable for a controlled test.\]

**Test-copy SQL:** \[Link to SQL that creates the copy and applies the
UPDATE.\]

**Downstream rerun steps:** \[List the steps rerun after the changed
input table, and link to the SQL.\]

### C. Before-and-after results

  Layer / output               Before update   After update   Difference
  -------------------------- --------------- -------------- ------------
  Changed input value              \[Value\]      \[Value\]    \[Value\]
  Curated field or measure         \[Value\]      \[Value\]    \[Value\]
  Serving row / measure            \[Value\]      \[Value\]    \[Value\]

**Trace explanation:** \[Explain how the changed input value moved
through the Curated transformation and affected---or did not
affect---the Serving output. Identify the relevant rows, fields,
filters, and aggregation.\]

**Evidence:** \[Link to before-and-after SQL and results.\]

### D. Restore the test input

Use `UPDATE` to restore the original value in the test copy, then rerun
the same downstream steps.

  Check              Restored result   Original baseline Match?
  ---------------- ----------------- ------------------- --------------
  Input value              \[Value\]           \[Value\] \[Yes / No\]
  Curated result           \[Value\]           \[Value\] \[Yes / No\]
  Serving result           \[Value\]           \[Value\] \[Yes / No\]

**Restoration SQL:** \[Link to the UPDATE statement.\]

**Interpretation:** \[Confirm whether the original output was restored.
Explain any remaining differences.\]

------------------------------------------------------------------------

## 4. History check --- only if current C2 rating is Developing

**If your current C2 rating is not Developing, omit this section and
record `C2: N/A` in the submission summary. If you are unsure of your
current C2 rating, ask the instructor.**

### History plan and selected case

**Current C2 rating:** \[Developing / Other / Awaiting confirmation\]

**P1 history plan:** \[Link to the relevant P1 plan and summarize the
intended history behavior.\]

**Value changed in Part 3:** `[column_name]`

**Past event or reporting period selected:** \[Identify the event, date,
or period.\]

**Original value:** \[Value\]

**Original result before the update:** \[Value and link to evidence.\]

### Predictions and observed behavior

  -----------------------------------------------------------------------
  History rule            Expected result after   Observed result
                          update                  
  ----------------------- ----------------------- -----------------------
  Use the value as it was \[Prediction\]          \[Observation, if
  at the time of the                              tested\]
  event                                           

  Use the latest value,   \[Prediction\]          \[Observation, if
  including for past                              tested\]
  events                                          
  -----------------------------------------------------------------------

**Rule tested:** \[Identify the rule currently used by the pipeline.\]

**After-update check:** \[Link to the query and result for the same
event or period.\]

**Interpretation:** \[Explain which history rule the pipeline follows
and how the evidence supports that conclusion.\]

**Connection to the P1 history plan:** \[State which rule the report
should follow and why. If actual behavior differs from the P1 plan,
describe the gap.\]

------------------------------------------------------------------------

## 5. Updated run order and reproducibility

Update the P2 build note with the Serving step and links. Keep the full
source-to-Serving run order here or link to the updated P2 build note.

  ----------------------------------------------------------------------------------------
               Step Operation     Input         Output / effect             SQL or
                                                                            instructions
  ----------------- ------------- ------------- --------------------------- --------------
                  1 Ingest GBIF   Public GBIF   Raw tables                  \[P2 ingestion
                    and Census    and Census                                SQL\]
                    data          sources                                   

                  2 Build Curated Raw tables    `FACT_GBIF_OCCURRENCE`,     \[P2 Curated
                    tables                      `DIM_URBAN_AREA`,           SQL\]
                                                `DIM_DATE`                  

                  3 Run P2        Raw and       Validation results          \[P2
                    acceptance    Curated                                   acceptance
                    checks        tables                                    SQL\]

                  4 Build Serving Curated       `[Serving table or view]`   \[Serving
                    output        tables                                    SQL\]

                  5 Run Serving   Curated and   Expected-versus-observed    \[Check SQL\]
                    quality check Serving       result                      
                                  objects                                   
  ----------------------------------------------------------------------------------------

**Inputs that must already exist:** \[List prerequisites.\]

**Replacement / append behavior:** \[State which operations replace,
append to, or update objects.\]

**Reproduction instructions:** \[Give any required project, dataset
location, variables, permissions, or execution notes.\]

------------------------------------------------------------------------

## 6. P3 evidence summary

  --------------------------------------------------------------------------
  Requirement             Evidence / result          SQL or result link
  ----------------------- -------------------------- -----------------------
  C2 --- History and      \[Developing only: history \[Link\]
  shared meaning          comparison and connection  
                          to P1. Otherwise: N/A.\]   

  C3 --- Layered pipeline \[Serving definition,      \[Links\]
                          grain, source-to-Serving   
                          run order, and field       
                          trace.\]                   

  C4 --- Reliable change  \[Same-input rerun,        \[Links\]
                          controlled update,         
                          before-and-after trace,    
                          and restoration.\]         

  C5 --- Quality and      \[Independent              \[Links\]
  traceability            expected-versus-observed   
                          check and                  
                          interpretation.\]          
  --------------------------------------------------------------------------


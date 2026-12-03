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

**Serving column / measure:** `[column_name]`

**What it measures:** \[Define the number and its unit or meaning.\]

**Curated source field(s) and rule:** \[Name the Curated field(s),
filters, joins, and aggregation rule used to calculate the Serving
measure.\]

**Expected-value query:** \[Link to the separate SQL query that
calculates the expected number directly from Curated data.\]

**Serving query or result:** \[Link to the query or saved result showing
the observed Serving number.\]

### Expected versus observed

  Measure                            Expected from Curated   Observed in Serving   Difference
  -------------------------------- ----------------------- --------------------- ------------
  \[Selected measure and scope\]                 \[Value\]             \[Value\]    \[Value\]

**What this comparison checks:** \[Explain what transformation, filter,
grouping, or join this independent calculation validates.\]

**Interpretation:** \[Explain whether the values match. If they do not,
describe the investigation, evidence, and any correction made.\]

### Extend the P2 field / measure trace

\[Extend one trace from the P2 build note through the Serving output.
Name the Serving column and the Curated field or rule it uses.\]

  --------------------------------------------------------------------------------------------------------------
  Trace step        Field / measure      BigQuery object                                       Transformation or
                                                                                               rule
  ----------------- -------------------- ----------------------------------------------------- -----------------
  Source            `gbifid` / \[source  `bigquery-public-data.gbif.occurrences`               \[Source
                    field\]                                                                    meaning\]

  Raw               `gbifid` / \[field\] `BIODIVERSITY_PROJECT_RAW.GBIF_RAW`                   \[P2 filter and
                                                                                               ingestion rule\]

  Curated           `gbifid`,            `BIODIVERSITY_PROJECT_CURATED.FACT_GBIF_OCCURRENCE`   \[Curated grain
                    `version_key`,                                                             and spatial
                    `specieskey`,                                                              assignment rule\]
                    `eventdate`                                                                

  Serving           `[serving_column]`   `[Serving object]`                                    \[Aggregation,
                                                                                               grouping, and
                                                                                               filters\]
  --------------------------------------------------------------------------------------------------------------

------------------------------------------------------------------------

## 3. Change one number and trace it

### A. Same-input rerun

Rerun the full pipeline using the same input data and configuration
before making a test change.

  Comparison                              Initial run   Same-input rerun Match?
  ------------------------------------- ------------- ------------------ --------------
  Serving row count                         \[Value\]          \[Value\] \[Yes / No\]
  Selected measure                          \[Value\]          \[Value\] \[Yes / No\]
  \[Additional key value, if useful\]       \[Value\]          \[Value\] \[Yes / No\]

**Evidence:** \[Link to both run results or saved query outputs.\]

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

### Repository and submission

-   **Repository URL:** \[URL\]
-   **Commit link or short identifier:** \[Commit\]
-   **Build note path:** \[Path to this note and updated P2 build note\]
-   **Serving SQL path:** \[Path\]
-   **Check / test SQL paths:** \[Paths\]
-   **Saved results / evidence paths:** \[Paths\]

### AI and tool-use note

\[Identify consequential AI or tool assistance and explain how you
checked suggestions, SQL, transformations, and interpretations against
the project requirements and observed BigQuery results.\]

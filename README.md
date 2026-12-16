# SEIS732 Project: Urban Biodiversity Data Product

A data warehousing project examining recorded biodiversity observations
in relation to urban geography.

![Urban Biodiversity dashboard](evidence/p4-dashboard-snap.png)

## Project overview

This repository contains project documentation, SQL, and supporting
evidence for the SEIS732 data warehousing project.

The analytical focus is recorded observations. Observation counts
should be interpreted in the context of observer effort, geographic
coverage, and limitations in the underlying source data.

## Project stages

| Stage | Focus | Documentation |
|---|---|---|
| P0 | Need, audience, dataset, and feasibility | [P0 Feasibility](docs/p0-feasibility.md) |
| P1 | Grain, model, history, and pipeline plan | [P1 Plan](docs/p1-plan.md) |
| P2 | Ingestion, curation, and acceptance checks | [P2 Build](docs/p2-build.md) |
| P3 | Serving, reliability, quality, and lineage | [P3 Serving](docs/p3-serving.md) |
| P4 | Access, data product, documentation, and defense | [P4 Product](docs/p4-product.md) |

## Repository organization

- `docs/` — project plans and model documentation
- `sql/` — source profiling and analytical SQL
- `evidence/` — compact, permitted supporting evidence
- `.gitignore` — exclusions for local files and sensitive material

## Data and reproducibility

SQL scripts should identify their source objects and document
important assumptions. Record compact results and methodology,
not full source extracts.

Do not commit credentials, secrets, restricted data, or source
extracts prohibited by course or source-provider requirements.

## Dashboard
[Urban Biodiversity](https://datastudio.google.com/s/r9yBgwkw2CI)
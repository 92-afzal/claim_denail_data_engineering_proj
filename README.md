# Claims Data Pipeline and Warehouse

## Overview
This project demonstrates the design and implementation of a production-style **data engineering pipeline** for healthcare claims data.  
The goal is to show how raw data can be ingested, standardized, modeled, and made analytics-ready at scale using modern data warehouse patterns.

The pipeline ingests multi-year **inpatient, outpatient, and beneficiary data**, derives denial events, and loads a **star schema** in Snowflake with full idempotency and data quality checks.

> Core message: **“I make data usable at scale.”**

---

## Architecture

**Flow**
1. Raw CSV files land in **AWS S3**
2. Snowflake **external stage** reads raw files
3. Data is loaded into **RAW** tables (source-faithful)
4. **STG views** standardize and normalize data
5. **DWH** star schema (dimensions + facts)
6. **Derived denials** generated from business rules
7. **MERGE-based idempotent loads**
8. **Data quality checks** validate outputs

```
S3
 └── RAW (Snowflake)
      └── STG (Views)
           └── DWH (Star Schema)
                ├── Dimensions
                └── Facts
```

---

## Tech Stack

- **AWS S3** – raw data storage
- **Snowflake** – cloud data warehouse
- **SQL** – transformations and modeling
- **Snowflake Notebooks** – development & EDA
- **MERGE-based ELT** – idempotent pipeline design

---

## Data Sources

### Raw Files
- Inpatient claims (2007–2010)
- Outpatient claims (2007–2010)
- Beneficiary summary data

Each source may contain:
- Schema differences across years
- Wide healthcare-style columns
- Codes with leading zeros or alphanumeric values

All codes are preserved as **STRING** to avoid data loss.

---

## Schema Design

### RAW Schema (Physical Tables)
Source-faithful ingestion with minimal transformation.

- `raw.inpatient_claims_raw`
- `raw.outpatient_claims_raw`
- `raw.beneficiary_summary_raw`

Characteristics:
- One table per domain (not per year)
- Multi-year data stored together
- Dates and amounts safely parsed
- Full source lineage retained

---

### STG Schema (Views)
Standardization and normalization layer.

- `stg.beneficiaries`
- `stg.claims`
- `stg.claim_procedures`

Responsibilities:
- Rename columns for analytics
- Union inpatient + outpatient claims
- Explode multi-valued HCPCS codes
- Prepare data for star schema loading

---

### DWH Schema (Star Schema)

#### Dimensions
- `dwh.dim_beneficiary`
- `dwh.dim_provider`
- `dwh.dim_procedure`
- `dwh.dim_date`

#### Facts
- `dwh.fact_claims`
- `dwh.fact_denials`
- `dwh.fact_claim_procedures` (bridge table)

**Design Notes**
- One row per claim in `fact_claims`
- One row per denial event in `fact_denials`
- Many-to-many claim–procedure relationship handled via bridge table
- Surrogate keys used for performance and joins

---

## Derived Denials

The source data does not provide a dedicated denials feed.  
Instead, denials are **derived deterministically** from payment behavior.

### Rule v1
```
claim_payment_amount = 0
```

Each derived denial includes:
- Claim reference
- Beneficiary and provider keys
- Denial date
- Reason code
- Rule documentation

This mirrors real-world healthcare analytics systems where denials are often inferred rather than explicitly provided.

---

## Idempotency & Late-Arriving Data

The pipeline is designed to be **safe to re-run**.

Techniques used:
- `MERGE` instead of `INSERT`
- Deterministic business keys (e.g. `claim_id`)
- `record_hash` to detect changes
- Updates only occur when data actually changes

This supports:
- Backfills
- Late-arriving claims
- Schema-safe reprocessing

---

## Data Quality Checks

Basic but effective checks are implemented:

- Null primary keys in fact tables
- Duplicate claim detection
- Missing dimension joins
- Denial count validation against staging logic

Results are written to:
```
ops.dq_results
```

This provides visibility into pipeline health.

---

## Key Engineering Concepts Demonstrated

- Data modeling (star schema)
- ELT pipeline design
- Schema mismatch handling
- Deduplication
- Derived datasets
- Idempotent processing
- Healthcare-specific data considerations
- Production-style SQL patterns

---

## How to Run (High Level)

1. Upload raw CSVs to S3
2. Create Snowflake external stage
3. Load RAW tables with `COPY INTO`
4. Create STG views
5. Load dimensions (MERGE)
6. Load facts (MERGE)
7. Run data quality checks

---

## Future Enhancements

- Incremental date-based loading
- Clustering on large fact tables
- Additional denial rules
- Orchestration with Airflow or Dagster
- BI dashboards on top of the warehouse

---

## Author
Muhammad Afzal
---
Built as a portfolio project to demonstrate real-world data engineering practices with healthcare claims data.

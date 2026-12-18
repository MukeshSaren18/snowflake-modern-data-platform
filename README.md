# Snowflake Modern Data Platform

![Snowflake](https://img.shields.io/badge/Snowflake-Cloud_Data_Warehouse-29B5E8?logo=snowflake&logoColor=white)
![dbt](https://img.shields.io/badge/dbt--snowflake-1.8-FF694B?logo=dbt&logoColor=white)
![Azure](https://img.shields.io/badge/Azure-Blob_%2B_Event_Grid-0078D4?logo=microsoftazure&logoColor=white)
![GitHub Actions](https://img.shields.io/badge/CI%2FCD-GitHub_Actions-2088FF?logo=githubactions&logoColor=white)
![Python](https://img.shields.io/badge/Python-3.11-3776AB?logo=python&logoColor=white)

An end-to-end **Snowflake Modern Data Platform** demonstrating production Snowflake engineering patterns across ingestion, incremental CDC, SCD Type 2 dimensional modeling, RBAC, dynamic data masking, operational recovery, and CI/CD — built using a synthetic European insurance policy and claims dataset (Ireland and Germany).

---

## Architecture

```mermaid
flowchart LR
    subgraph Source["Source Layer (Synthetic Insurance Data)"]
        GEN["Python Data Generator\n(Day 1 Baseline + Day 2 SCD2 Delta)"]
        BLOB["Azure Blob Storage\n(CSV Landing Container)"]
        EG["Azure Event Grid\n(Storage Queue)"]
        GEN --> BLOB
        BLOB --> EG
    end

    subgraph Ingest["Snowflake RAW Schema (INS_LOADER)"]
        PIPE["Snowpipe\n(AUTO_INGEST = TRUE)\n+ COPY INTO Fallback"]
        RAW["RAW Tables\nBROKERS_RAW · POLICYHOLDERS_RAW\nPOLICIES_RAW · CLAIMS_RAW"]
        STR["Append-Only Streams\nSTR_POLICYHOLDERS_RAW\nSTR_CLAIMS_RAW"]
        EG --> PIPE
        BLOB --> PIPE
        PIPE --> RAW
        RAW --> STR
    end

    subgraph Transform["STAGING & ANALYTICS (INS_TRANSFORMER)"]
        TASK["Scheduled Tasks\n(SYSTEM$STREAM_HAS_DATA)\nNative SQL SCD2 MERGE"]
        DBT["dbt-snowflake\nStaging Views -> Snapshots (SCD2)\nDim/Fact Tables -> Data Marts"]
        STR --> TASK
        RAW --> DBT
        TASK --> DBT
    end

    subgraph Governance["GOVERNANCE & OPS (INS_PII_ADMIN / INS_ANALYST)"]
        MASK["Dynamic Data Masking\nMASK_EMAIL · MASK_PHONE · MASK_IBAN"]
        TT["Time Travel & Zero-Copy Clone\nBEFORE(STATEMENT) · UNDROP · PR Clone"]
        BI["Power BI / Analyst Queries\n(INS_ANALYST -> Masked PII)"]
        DBT --> MASK
        MASK --> BI
        DBT -.-> TT
    end

    subgraph CICD["CI/CD (GitHub Actions)"]
        PR["Pull Request"] --> CLONE["Zero-Copy Schema Clone\n(ANALYTICS_PR_N)"]
        CLONE --> BUILD["dbt build + Data Quality Tests"]
        BUILD --> DROP["Drop Temporary PR Schema"]
    end
```

---

## Capabilities Implemented (Claim-to-Code Map)

| Capability | Implementation | File |
|---|---|---|
| **Snowpipe** | Azure Blob Storage Integration, Event Grid Notification Integration, `CREATE PIPE ... AUTO_INGEST = TRUE` for policyholders & claims, plus an internal stage `COPY INTO` fallback for trial accounts | [`sql/03_snowpipe_azure_ingest.sql`](sql/03_snowpipe_azure_ingest.sql) |
| **Streams & Tasks** | Append-only Streams on `RAW.POLICYHOLDERS_RAW` and `RAW.CLAIMS_RAW` feeding scheduled Snowflake Tasks guarded by `SYSTEM$STREAM_HAS_DATA()` | [`sql/04_streams_tasks_scd2.sql`](sql/04_streams_tasks_scd2.sql) |
| **SCD Type 2** | Implemented both ways: (1) Native Snowflake SQL `MERGE` expiring old versions & inserting new current versions; (2) `dbt snapshot` (`snap_policyholders`) feeding `dim_policyholders` | [`sql/04_streams_tasks_scd2.sql`](sql/04_streams_tasks_scd2.sql), [`dbt_project/snapshots/snap_policyholders.sql`](dbt_project/snapshots/snap_policyholders.sql) |
| **RBAC** | 4-role least-privilege hierarchy (`INS_LOADER`, `INS_TRANSFORMER`, `INS_ANALYST`, `INS_PII_ADMIN` rolling up to `SYSADMIN`) with schema, warehouse, and `FUTURE TABLES` grants | [`sql/02_rbac_roles_and_grants.sql`](sql/02_rbac_roles_and_grants.sql) |
| **Dynamic Data Masking** | Column-level masking policies on `email`, `phone`, and `iban` visible in clear text only to `INS_PII_ADMIN` / `ACCOUNTADMIN`, and masked for `INS_ANALYST` and `INS_TRANSFORMER` | [`sql/05_dynamic_data_masking.sql`](sql/05_dynamic_data_masking.sql) |
| **Time Travel & Cloning** | Runnable demo recovering from an accidental `UPDATE` via `BEFORE (STATEMENT => $qid)`, recovering a dropped table via `UNDROP TABLE`, and zero-copy schema cloning | [`sql/06_time_travel_and_cloning.sql`](sql/06_time_travel_and_cloning.sql) |
| **CI/CD (GitHub Actions)** | PR workflow that zero-copy clones `INSURANCE_DB.ANALYTICS` into `ANALYTICS_PR_<N>`, runs `dbt build` (models, snapshots, schema & singular tests), and drops the PR schema on completion | [`.github/workflows/dbt_snowflake_ci.yml`](.github/workflows/dbt_snowflake_ci.yml), [`dbt_project/macros/ci_schema_clone.sql`](dbt_project/macros/ci_schema_clone.sql) |

---

## RBAC Role Hierarchy

```mermaid
flowchart BT
    ANALYST["INS_ANALYST\n(Read-only ANALYTICS\nMasked PII · INS_BI_WH)"]
    PII["INS_PII_ADMIN\n(Governance & Unmasked PII)"]
    LOADER["INS_LOADER\n(RAW Ingestion · Snowpipe\nINS_INGEST_WH)"]
    TRANS["INS_TRANSFORMER\n(dbt · Streams · Tasks · SCD2\nINS_TRANSFORM_WH)"]
    SYS["SYSADMIN"]

    ANALYST --> PII
    PII --> SYS
    LOADER --> SYS
    TRANS --> SYS
```

---

## Synthetic Insurance Dataset

Generated via [`data/generate_insurance_data.py`](data/generate_insurance_data.py) with pre-generated sample CSVs in [`data/sample/`](data/sample/):

- **Day 1 (`data/sample/day1/`):** 12 independent brokers (IE & DE), 100 policyholders (with synthetic PII: email, phone, IBAN), 160 policies (`UNIT_LINKED_PENSION`, `LIFE_PROTECTION`, `SAVINGS_PLAN`, `INCOME_PROTECTION`), and 80 claims.
- **Day 2 (`data/sample/day2/`):** Incremental delta batch with **15 policyholder city/risk-tier updates** + 5 new policyholders (designed to trigger Streams, Tasks, and SCD Type 2 version history) plus 5 claim status updates and 10 new claims.

---

## Quickstart

### 1. Local Validation (No Snowflake Account Required)
```bash
python3 -m venv .venv && source .venv/bin/activate
pip install pytest pyyaml
python data/generate_insurance_data.py
pytest -v tests/test_platform_integrity.py
```

### 2. Deploy to Snowflake (Trial or Dev Account)
Run the SQL scripts in Snowsight or SnowSQL in numerical order:
1. `sql/01_setup_db_and_warehouses.sql`
2. `sql/02_rbac_roles_and_grants.sql`
3. `sql/03_snowpipe_azure_ingest.sql` *(use Option A with Azure Blob + Event Grid, or Option B with `LOCAL_INSURANCE_STAGE` + `COPY INTO`)*
4. `sql/04_streams_tasks_scd2.sql` *(load `day1/`, execute tasks, then load `day2/` and execute tasks to observe SCD Type 2 history)*
5. `sql/05_dynamic_data_masking.sql` *(verify masked vs unmasked output across `INS_ANALYST` and `INS_PII_ADMIN`)*
6. `sql/06_time_travel_and_cloning.sql` *(run Time Travel `BEFORE STATEMENT`, `UNDROP TABLE`, and zero-copy clone demos)*

### 3. Run dbt Models, Snapshots & Tests
```bash
pip install -r requirements.txt
cp dbt_project/profiles.yml.example ~/.dbt/profiles.yml
# Export SNOWFLAKE_ACCOUNT, SNOWFLAKE_USER, SNOWFLAKE_PASSWORD
cd dbt_project
dbt deps
dbt build --target dev
```

### 4. Enable Snowflake PR CI in GitHub Actions
Add repository secrets `SNOWFLAKE_ACCOUNT`, `SNOWFLAKE_USER`, and `SNOWFLAKE_PASSWORD`. Opening a pull request modifying `dbt_project/**` or `sql/**` automatically clones `ANALYTICS`, runs `dbt build --target ci`, and drops the temporary PR schema when done.

-- ============================================================================
-- 01_setup_db_and_warehouses.sql
-- Sets up the database, medallion-style schemas, and workload-isolated
-- virtual warehouses for the Insurance Data Platform.
-- ============================================================================

USE ROLE SYSADMIN;

-- 1. Database with explicit Time Travel retention (7 days for Enterprise; adjust to 1 for Standard)
CREATE DATABASE IF NOT EXISTS INSURANCE_DB
    DATA_RETENTION_TIME_IN_DAYS = 7
    COMMENT = 'Governed European life, pension, and protection insurance data platform';

-- 2. Schemas following RAW -> STAGING -> ANALYTICS + GOVERNANCE separation
CREATE SCHEMA IF NOT EXISTS INSURANCE_DB.RAW
    COMMENT = 'Landing zone for Snowpipe / COPY INTO ingestion from Azure Blob Storage';

CREATE SCHEMA IF NOT EXISTS INSURANCE_DB.STAGING
    COMMENT = 'Stream-fed cleaned and deduplicated operational tables';

CREATE SCHEMA IF NOT EXISTS INSURANCE_DB.ANALYTICS
    COMMENT = 'Curated dimensional models (SCD Type 2 dims, facts, and BI data marts)';

CREATE SCHEMA IF NOT EXISTS INSURANCE_DB.SNAPSHOTS
    COMMENT = 'dbt SCD Type 2 snapshot tables';

CREATE SCHEMA IF NOT EXISTS INSURANCE_DB.GOVERNANCE
    COMMENT = 'Central schema for Dynamic Data Masking policies, row access policies, and tags';

-- 3. Workload-isolated virtual warehouses (auto-suspend = 60s for cost control)
CREATE WAREHOUSE IF NOT EXISTS INS_INGEST_WH
    WAREHOUSE_SIZE = 'XSMALL'
    AUTO_SUSPEND = 60
    AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'Warehouse for batch COPY INTO and stream-driven ingestion tasks';

CREATE WAREHOUSE IF NOT EXISTS INS_TRANSFORM_WH
    WAREHOUSE_SIZE = 'SMALL'
    AUTO_SUSPEND = 60
    AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'Warehouse for dbt transformations, SCD Type 2 merges, and CI/CD runs';

CREATE WAREHOUSE IF NOT EXISTS INS_BI_WH
    WAREHOUSE_SIZE = 'XSMALL'
    AUTO_SUSPEND = 60
    AUTO_RESUME = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'Read-only analytics warehouse for Power BI and analyst queries';

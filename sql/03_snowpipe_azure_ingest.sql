-- ============================================================================
-- 03_snowpipe_azure_ingest.sql
-- Configures:
--   1. RAW landing tables for brokers, policyholders, policies, and claims
--   2. CSV file format
--   3. Azure Blob Storage Integration + Azure Event Grid Notification Integration
--   4. External Stage + Snowpipe (AUTO_INGEST = TRUE)
--   5. Internal Stage + manual COPY INTO fallback for local/trial runs
-- ============================================================================

USE ROLE ACCOUNTADMIN;
USE DATABASE INSURANCE_DB;
USE SCHEMA RAW;
USE WAREHOUSE INS_INGEST_WH;

-- 1. File format for CSV ingestion
CREATE OR REPLACE FILE FORMAT INSURANCE_DB.RAW.INS_CSV_FORMAT
    TYPE = 'CSV'
    FIELD_DELIMITER = ','
    SKIP_HEADER = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    NULL_IF = ('', 'NULL', 'null')
    EMPTY_FIELD_AS_NULL = TRUE
    TRIM_SPACE = TRUE;

-- 2. RAW landing tables (with ingestion metadata columns)
CREATE OR REPLACE TABLE INSURANCE_DB.RAW.BROKERS_RAW (
    broker_id       VARCHAR(20),
    broker_name     VARCHAR(150),
    region          VARCHAR(80),
    country_code    VARCHAR(5),
    commission_rate NUMBER(6,4),
    active_flag     VARCHAR(1),
    updated_at      TIMESTAMP_NTZ,
    _source_file    VARCHAR(255) DEFAULT METADATA$FILENAME,
    _ingested_at    TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

CREATE OR REPLACE TABLE INSURANCE_DB.RAW.POLICYHOLDERS_RAW (
    policyholder_id VARCHAR(20),
    first_name      VARCHAR(80),
    last_name       VARCHAR(80),
    email           VARCHAR(150),
    phone           VARCHAR(40),
    iban            VARCHAR(40),
    date_of_birth   DATE,
    city            VARCHAR(80),
    country_code    VARCHAR(5),
    risk_tier       VARCHAR(20),
    updated_at      TIMESTAMP_NTZ,
    _source_file    VARCHAR(255) DEFAULT METADATA$FILENAME,
    _ingested_at    TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

CREATE OR REPLACE TABLE INSURANCE_DB.RAW.POLICIES_RAW (
    policy_id       VARCHAR(20),
    policyholder_id VARCHAR(20),
    broker_id       VARCHAR(20),
    product_type    VARCHAR(50),
    policy_status   VARCHAR(20),
    currency        VARCHAR(5),
    sum_assured     NUMBER(14,2),
    annual_premium  NUMBER(12,2),
    start_date      DATE,
    maturity_date   DATE,
    updated_at      TIMESTAMP_NTZ,
    _source_file    VARCHAR(255) DEFAULT METADATA$FILENAME,
    _ingested_at    TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

CREATE OR REPLACE TABLE INSURANCE_DB.RAW.CLAIMS_RAW (
    claim_id        VARCHAR(20),
    policy_id       VARCHAR(20),
    policyholder_id VARCHAR(20),
    claim_type      VARCHAR(50),
    claim_status    VARCHAR(30),
    claim_amount    NUMBER(14,2),
    currency        VARCHAR(5),
    claim_date      DATE,
    updated_at      TIMESTAMP_NTZ,
    _source_file    VARCHAR(255) DEFAULT METADATA$FILENAME,
    _ingested_at    TIMESTAMP_NTZ DEFAULT CURRENT_TIMESTAMP()
);

-- ============================================================================
-- OPTION A: Production Snowpipe Auto-Ingest from Azure Blob Storage + Event Grid
-- Replace <AZURE_TENANT_ID>, <STORAGE_ACCOUNT>, and <QUEUE_NAME> with real values.
-- ============================================================================

CREATE STORAGE INTEGRATION IF NOT EXISTS AZURE_INSURANCE_INT
    TYPE = EXTERNAL_STAGE
    STORAGE_PROVIDER = 'AZURE'
    ENABLED = TRUE
    AZURE_TENANT_ID = '<AZURE_TENANT_ID>'
    STORAGE_ALLOWED_LOCATIONS = ('azure://<STORAGE_ACCOUNT>.blob.core.windows.net/insurance-landing/');

CREATE NOTIFICATION INTEGRATION IF NOT EXISTS AZURE_INSURANCE_EVENTGRID_INT
    ENABLED = TRUE
    TYPE = QUEUE
    NOTIFICATION_PROVIDER = AZURE_STORAGE_QUEUE
    AZURE_STORAGE_QUEUE_PRIMARY_URI = 'https://<STORAGE_ACCOUNT>.queue.core.windows.net/<QUEUE_NAME>'
    AZURE_TENANT_ID = '<AZURE_TENANT_ID>';

-- Run DESC to retrieve AZURE_CONSENT_URL and AZURE_MULTI_TENANT_APP_NAME for Azure RBAC consent:
-- DESC STORAGE INTEGRATION AZURE_INSURANCE_INT;
-- DESC NOTIFICATION INTEGRATION AZURE_INSURANCE_EVENTGRID_INT;

GRANT USAGE ON INTEGRATION AZURE_INSURANCE_INT TO ROLE INS_LOADER;
GRANT USAGE ON INTEGRATION AZURE_INSURANCE_EVENTGRID_INT TO ROLE INS_LOADER;

CREATE OR REPLACE STAGE INSURANCE_DB.RAW.AZURE_INSURANCE_STAGE
    URL = 'azure://<STORAGE_ACCOUNT>.blob.core.windows.net/insurance-landing/'
    STORAGE_INTEGRATION = AZURE_INSURANCE_INT
    FILE_FORMAT = INSURANCE_DB.RAW.INS_CSV_FORMAT;

-- Auto-ingest Snowpipes triggered by Azure Event Grid notifications
CREATE OR REPLACE PIPE INSURANCE_DB.RAW.PIPE_POLICYHOLDERS_AUTO
    AUTO_INGEST = TRUE
    INTEGRATION = 'AZURE_INSURANCE_EVENTGRID_INT'
    COMMENT = 'Auto-ingests policyholder CSV drops from Azure Blob Storage'
AS
COPY INTO INSURANCE_DB.RAW.POLICYHOLDERS_RAW (
    policyholder_id, first_name, last_name, email, phone, iban,
    date_of_birth, city, country_code, risk_tier, updated_at, _source_file
)
FROM (
    SELECT $1, $2, $3, $4, $5, $6, $7::DATE, $8, $9, $10, $11::TIMESTAMP_NTZ, METADATA$FILENAME
    FROM @INSURANCE_DB.RAW.AZURE_INSURANCE_STAGE/policyholders/
)
FILE_FORMAT = (FORMAT_NAME = INSURANCE_DB.RAW.INS_CSV_FORMAT)
ON_ERROR = 'CONTINUE';

CREATE OR REPLACE PIPE INSURANCE_DB.RAW.PIPE_CLAIMS_AUTO
    AUTO_INGEST = TRUE
    INTEGRATION = 'AZURE_INSURANCE_EVENTGRID_INT'
    COMMENT = 'Auto-ingests claims CSV drops from Azure Blob Storage'
AS
COPY INTO INSURANCE_DB.RAW.CLAIMS_RAW (
    claim_id, policy_id, policyholder_id, claim_type, claim_status,
    claim_amount, currency, claim_date, updated_at, _source_file
)
FROM (
    SELECT $1, $2, $3, $4, $5, $6::NUMBER(14,2), $7, $8::DATE, $9::TIMESTAMP_NTZ, METADATA$FILENAME
    FROM @INSURANCE_DB.RAW.AZURE_INSURANCE_STAGE/claims/
)
FILE_FORMAT = (FORMAT_NAME = INSURANCE_DB.RAW.INS_CSV_FORMAT)
ON_ERROR = 'CONTINUE';

-- Monitor Snowpipe health:
-- SELECT SYSTEM$PIPE_STATUS('INSURANCE_DB.RAW.PIPE_POLICYHOLDERS_AUTO');
-- SELECT * FROM TABLE(INFORMATION_SCHEMA.COPY_HISTORY(TABLE_NAME => 'POLICYHOLDERS_RAW', START_TIME => DATEADD(hours, -24, CURRENT_TIMESTAMP())));

-- ============================================================================
-- OPTION B: Local / Trial Internal Stage + COPY INTO (no Azure subscription required)
-- Upload data/sample/day1/*.csv and day2/*.csv via SnowSQL PUT or Snowsight UI.
-- ============================================================================

CREATE OR REPLACE STAGE INSURANCE_DB.RAW.LOCAL_INSURANCE_STAGE
    FILE_FORMAT = INSURANCE_DB.RAW.INS_CSV_FORMAT
    COMMENT = 'Internal named stage for local CSV uploads via SnowSQL PUT or Snowsight';

-- Example SnowSQL PUT commands:
-- PUT file://data/sample/day1/brokers.csv       @INSURANCE_DB.RAW.LOCAL_INSURANCE_STAGE/day1/;
-- PUT file://data/sample/day1/policyholders.csv @INSURANCE_DB.RAW.LOCAL_INSURANCE_STAGE/day1/;
-- PUT file://data/sample/day1/policies.csv      @INSURANCE_DB.RAW.LOCAL_INSURANCE_STAGE/day1/;
-- PUT file://data/sample/day1/claims.csv        @INSURANCE_DB.RAW.LOCAL_INSURANCE_STAGE/day1/;

-- Example COPY INTO for Day 1 load:
COPY INTO INSURANCE_DB.RAW.POLICYHOLDERS_RAW (
    policyholder_id, first_name, last_name, email, phone, iban,
    date_of_birth, city, country_code, risk_tier, updated_at, _source_file
)
FROM (
    SELECT $1, $2, $3, $4, $5, $6, $7::DATE, $8, $9, $10, $11::TIMESTAMP_NTZ, METADATA$FILENAME
    FROM @INSURANCE_DB.RAW.LOCAL_INSURANCE_STAGE/day1/policyholders.csv
)
ON_ERROR = 'ABORT_STATEMENT';

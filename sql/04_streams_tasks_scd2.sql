-- ============================================================================
-- 04_streams_tasks_scd2.sql
-- Demonstrates incremental CDC processing in Snowflake:
--   1. Streams on RAW.POLICYHOLDERS_RAW and RAW.CLAIMS_RAW
--   2. Target SCD Type 2 dimension (STAGING.DIM_POLICYHOLDERS_SCD2)
--   3. Scheduled Task guarded by SYSTEM$STREAM_HAS_DATA() executing a
--      native Snowflake SQL SCD Type 2 MERGE (closes old row, inserts new version)
--   4. Child Task merging incremental claims updates into STAGING.CLAIMS_CURRENT
-- ============================================================================

USE ROLE INS_TRANSFORMER;
USE DATABASE INSURANCE_DB;
USE WAREHOUSE INS_TRANSFORM_WH;

-- 1. Create Streams on RAW tables (append-only since Snowpipe / COPY INTO appends)
CREATE OR REPLACE STREAM INSURANCE_DB.RAW.STR_POLICYHOLDERS_RAW
    ON TABLE INSURANCE_DB.RAW.POLICYHOLDERS_RAW
    APPEND_ONLY = TRUE
    COMMENT = 'Captures newly ingested policyholder rows from RAW';

CREATE OR REPLACE STREAM INSURANCE_DB.RAW.STR_CLAIMS_RAW
    ON TABLE INSURANCE_DB.RAW.CLAIMS_RAW
    APPEND_ONLY = TRUE
    COMMENT = 'Captures newly ingested claim rows from RAW';

-- 2. Target SCD Type 2 table in STAGING
CREATE OR REPLACE TABLE INSURANCE_DB.STAGING.DIM_POLICYHOLDERS_SCD2 (
    policyholder_sk  NUMBER AUTOINCREMENT START 1 INCREMENT 1,
    policyholder_id  VARCHAR(20) NOT NULL,
    first_name       VARCHAR(80),
    last_name        VARCHAR(80),
    email            VARCHAR(150),
    phone            VARCHAR(40),
    iban             VARCHAR(40),
    date_of_birth    DATE,
    city             VARCHAR(80),
    country_code     VARCHAR(5),
    risk_tier        VARCHAR(20),
    record_hash      VARCHAR(64),
    valid_from       TIMESTAMP_NTZ NOT NULL,
    valid_to         TIMESTAMP_NTZ DEFAULT TO_TIMESTAMP_NTZ('9999-12-31 23:59:59'),
    is_current       BOOLEAN DEFAULT TRUE
);

CREATE OR REPLACE TABLE INSURANCE_DB.STAGING.CLAIMS_CURRENT (
    claim_id         VARCHAR(20) PRIMARY KEY,
    policy_id        VARCHAR(20),
    policyholder_id  VARCHAR(20),
    claim_type       VARCHAR(50),
    claim_status     VARCHAR(30),
    claim_amount     NUMBER(14,2),
    currency         VARCHAR(5),
    claim_date       DATE,
    updated_at       TIMESTAMP_NTZ
);

-- 3. Scheduled Task: Native Snowflake SQL SCD Type 2 MERGE driven by Stream
--    Runs every 5 minutes ONLY when STR_POLICYHOLDERS_RAW has unconsumed rows.
CREATE OR REPLACE TASK INSURANCE_DB.STAGING.TSK_MERGE_POLICYHOLDERS_SCD2
    WAREHOUSE = INS_TRANSFORM_WH
    SCHEDULE = '5 MINUTE'
    WHEN SYSTEM$STREAM_HAS_DATA('INSURANCE_DB.RAW.STR_POLICYHOLDERS_RAW')
AS
MERGE INTO INSURANCE_DB.STAGING.DIM_POLICYHOLDERS_SCD2 AS tgt
USING (
    -- For each changed/new policyholder in the stream, generate two rows when updating:
    --   action = 'EXPIRE' -> matches current open row and closes valid_to / is_current = FALSE
    --   action = 'INSERT' -> does not match (join key NULL), inserting the new current version
    WITH latest_stream AS (
        SELECT
            policyholder_id, first_name, last_name, email, phone, iban,
            date_of_birth, city, country_code, risk_tier, updated_at,
            SHA2(CONCAT_WS('|',
                COALESCE(email, ''), COALESCE(phone, ''),
                COALESCE(city, ''), COALESCE(country_code, ''),
                COALESCE(risk_tier, '')
            ), 256) AS record_hash
        FROM INSURANCE_DB.RAW.STR_POLICYHOLDERS_RAW
        QUALIFY ROW_NUMBER() OVER (PARTITION BY policyholder_id ORDER BY updated_at DESC) = 1
    ),
    changed_rows AS (
        SELECT s.*, d.policyholder_sk AS existing_sk
        FROM latest_stream s
        LEFT JOIN INSURANCE_DB.STAGING.DIM_POLICYHOLDERS_SCD2 d
            ON s.policyholder_id = d.policyholder_id
           AND d.is_current = TRUE
        WHERE d.policyholder_sk IS NULL
           OR d.record_hash <> s.record_hash
    )
    -- Branch 1: Expire existing current record if changed
    SELECT
        existing_sk AS merge_sk,
        policyholder_id, first_name, last_name, email, phone, iban,
        date_of_birth, city, country_code, risk_tier, record_hash, updated_at,
        'EXPIRE' AS merge_action
    FROM changed_rows
    WHERE existing_sk IS NOT NULL
    UNION ALL
    -- Branch 2: Insert new current record (for both brand-new and changed policyholders)
    SELECT
        NULL AS merge_sk,
        policyholder_id, first_name, last_name, email, phone, iban,
        date_of_birth, city, country_code, risk_tier, record_hash, updated_at,
        'INSERT' AS merge_action
    FROM changed_rows
) AS src
ON tgt.policyholder_sk = src.merge_sk
WHEN MATCHED AND src.merge_action = 'EXPIRE' THEN
    UPDATE SET
        tgt.valid_to   = src.updated_at,
        tgt.is_current = FALSE
WHEN NOT MATCHED AND src.merge_action = 'INSERT' THEN
    INSERT (
        policyholder_id, first_name, last_name, email, phone, iban,
        date_of_birth, city, country_code, risk_tier, record_hash,
        valid_from, valid_to, is_current
    )
    VALUES (
        src.policyholder_id, src.first_name, src.last_name, src.email, src.phone, src.iban,
        src.date_of_birth, src.city, src.country_code, src.risk_tier, src.record_hash,
        src.updated_at, TO_TIMESTAMP_NTZ('9999-12-31 23:59:59'), TRUE
    );

-- 4. Scheduled Task: Incremental Claims Upsert driven by Stream
CREATE OR REPLACE TASK INSURANCE_DB.STAGING.TSK_MERGE_CLAIMS_CURRENT
    WAREHOUSE = INS_TRANSFORM_WH
    SCHEDULE = '5 MINUTE'
    WHEN SYSTEM$STREAM_HAS_DATA('INSURANCE_DB.RAW.STR_CLAIMS_RAW')
AS
MERGE INTO INSURANCE_DB.STAGING.CLAIMS_CURRENT AS tgt
USING (
    SELECT claim_id, policy_id, policyholder_id, claim_type, claim_status,
           claim_amount, currency, claim_date, updated_at
    FROM INSURANCE_DB.RAW.STR_CLAIMS_RAW
    QUALIFY ROW_NUMBER() OVER (PARTITION BY claim_id ORDER BY updated_at DESC) = 1
) AS src
ON tgt.claim_id = src.claim_id
WHEN MATCHED AND src.updated_at >= tgt.updated_at THEN
    UPDATE SET
        tgt.claim_status = src.claim_status,
        tgt.claim_amount = src.claim_amount,
        tgt.updated_at   = src.updated_at
WHEN NOT MATCHED THEN
    INSERT (claim_id, policy_id, policyholder_id, claim_type, claim_status, claim_amount, currency, claim_date, updated_at)
    VALUES (src.claim_id, src.policy_id, src.policyholder_id, src.claim_type, src.claim_status, src.claim_amount, src.currency, src.claim_date, src.updated_at);

-- Enable tasks (or trigger manually during demo with EXECUTE TASK):
ALTER TASK INSURANCE_DB.STAGING.TSK_MERGE_POLICYHOLDERS_SCD2 RESUME;
ALTER TASK INSURANCE_DB.STAGING.TSK_MERGE_CLAIMS_CURRENT     RESUME;

-- Demo verification after loading Day 1 + Day 2 batches:
-- EXECUTE TASK INSURANCE_DB.STAGING.TSK_MERGE_POLICYHOLDERS_SCD2;
-- SELECT policyholder_id, city, risk_tier, valid_from, valid_to, is_current
-- FROM INSURANCE_DB.STAGING.DIM_POLICYHOLDERS_SCD2
-- WHERE policyholder_id = 'PH-00001'
-- ORDER BY valid_from;

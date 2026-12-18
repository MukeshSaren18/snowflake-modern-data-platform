-- ============================================================================
-- 06_time_travel_and_cloning.sql
-- Hands-on operational recovery and dev-workflow demos:
--   Demo 1: Recovering from an accidental bad UPDATE using Time Travel (BEFORE STATEMENT)
--   Demo 2: Recovering an accidentally dropped table using UNDROP TABLE
--   Demo 3: Zero-copy Schema Cloning for isolated PR / CI environments
-- ============================================================================

USE ROLE INS_TRANSFORMER;
USE DATABASE INSURANCE_DB;
USE WAREHOUSE INS_TRANSFORM_WH;

-- ----------------------------------------------------------------------------
-- DEMO 1: Recover from an accidental bad UPDATE (missing WHERE clause)
-- ----------------------------------------------------------------------------
CREATE OR REPLACE TABLE INSURANCE_DB.STAGING.CLAIMS_RECOVERY_DEMO
    CLONE INSURANCE_DB.STAGING.CLAIMS_CURRENT;

-- Step 1a: Inspect healthy baseline
SELECT claim_status, COUNT(*) AS cnt, SUM(claim_amount) AS total_eur
FROM INSURANCE_DB.STAGING.CLAIMS_RECOVERY_DEMO
GROUP BY claim_status;

-- Step 1b: Simulate a bad UPDATE (overwrites every claim_amount to 0)
UPDATE INSURANCE_DB.STAGING.CLAIMS_RECOVERY_DEMO
SET claim_amount = 0;

-- Capture the query ID of the bad UPDATE
SET bad_update_qid = LAST_QUERY_ID();

-- Confirm data is corrupted (total_eur = 0)
SELECT SUM(claim_amount) AS corrupted_total_eur
FROM INSURANCE_DB.STAGING.CLAIMS_RECOVERY_DEMO;

-- Step 1c: Restore the table state from immediately BEFORE the bad statement
CREATE OR REPLACE TABLE INSURANCE_DB.STAGING.CLAIMS_RECOVERY_DEMO AS
SELECT *
FROM INSURANCE_DB.STAGING.CLAIMS_RECOVERY_DEMO
BEFORE (STATEMENT => $bad_update_qid);

-- Confirm data is fully restored
SELECT claim_status, COUNT(*) AS cnt, SUM(claim_amount) AS restored_total_eur
FROM INSURANCE_DB.STAGING.CLAIMS_RECOVERY_DEMO
GROUP BY claim_status;

-- ----------------------------------------------------------------------------
-- DEMO 2: Recover an accidentally dropped table with UNDROP TABLE
-- ----------------------------------------------------------------------------
DROP TABLE INSURANCE_DB.STAGING.CLAIMS_RECOVERY_DEMO;

-- Verify it is gone (would raise "does not exist")
-- SELECT COUNT(*) FROM INSURANCE_DB.STAGING.CLAIMS_RECOVERY_DEMO;

-- Restore instantaneously from Time Travel metadata (zero data copy)
UNDROP TABLE INSURANCE_DB.STAGING.CLAIMS_RECOVERY_DEMO;

-- Confirm row count is back
SELECT COUNT(*) AS recovered_row_count
FROM INSURANCE_DB.STAGING.CLAIMS_RECOVERY_DEMO;

-- Clean up demo table
DROP TABLE IF EXISTS INSURANCE_DB.STAGING.CLAIMS_RECOVERY_DEMO;

-- ----------------------------------------------------------------------------
-- DEMO 3: Zero-Copy Schema Clone for PR / CI Isolation
-- Used by .github/workflows/dbt_snowflake_ci.yml to test dbt builds safely
-- without duplicating storage costs.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE SCHEMA INSURANCE_DB.ANALYTICS_PR_DEMO
    CLONE INSURANCE_DB.ANALYTICS
    COMMENT = 'Zero-copy clone of ANALYTICS for pull request validation';

-- Verify cloned objects
SHOW TABLES IN SCHEMA INSURANCE_DB.ANALYTICS_PR_DEMO;

-- Tear down after CI finishes
DROP SCHEMA IF EXISTS INSURANCE_DB.ANALYTICS_PR_DEMO;

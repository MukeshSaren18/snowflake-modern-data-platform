-- ============================================================================
-- 05_dynamic_data_masking.sql
-- Implements Dynamic Data Masking policies on PII columns (email, phone, IBAN):
--   - INS_PII_ADMIN / ACCOUNTADMIN see clear-text values
--   - INS_ANALYST and INS_TRANSFORMER see masked values
-- ============================================================================

USE ROLE INS_PII_ADMIN;
USE DATABASE INSURANCE_DB;
USE SCHEMA GOVERNANCE;

-- 1. Email masking policy (preserves domain for analytics while hiding identity)
CREATE OR REPLACE MASKING POLICY INSURANCE_DB.GOVERNANCE.MASK_EMAIL
AS (val VARCHAR) RETURNS VARCHAR ->
    CASE
        WHEN CURRENT_ROLE() IN ('INS_PII_ADMIN', 'ACCOUNTADMIN') THEN val
        WHEN val IS NULL THEN NULL
        ELSE CONCAT('***@', SPLIT_PART(val, '@', 2))
    END
    COMMENT = 'Masks policyholder email address for non-PII roles';

-- 2. Phone masking policy (shows only last 4 digits)
CREATE OR REPLACE MASKING POLICY INSURANCE_DB.GOVERNANCE.MASK_PHONE
AS (val VARCHAR) RETURNS VARCHAR ->
    CASE
        WHEN CURRENT_ROLE() IN ('INS_PII_ADMIN', 'ACCOUNTADMIN') THEN val
        WHEN val IS NULL THEN NULL
        ELSE CONCAT('***-***-', RIGHT(val, 4))
    END
    COMMENT = 'Masks policyholder phone number for non-PII roles';

-- 3. IBAN masking policy (shows country prefix + last 4 digits)
CREATE OR REPLACE MASKING POLICY INSURANCE_DB.GOVERNANCE.MASK_IBAN
AS (val VARCHAR) RETURNS VARCHAR ->
    CASE
        WHEN CURRENT_ROLE() IN ('INS_PII_ADMIN', 'ACCOUNTADMIN') THEN val
        WHEN val IS NULL THEN NULL
        ELSE CONCAT(LEFT(val, 2), '**************', RIGHT(val, 4))
    END
    COMMENT = 'Masks policyholder IBAN for non-PII roles';

-- 4. Attach masking policies to STAGING and ANALYTICS policyholder dimensions
ALTER TABLE IF EXISTS INSURANCE_DB.STAGING.DIM_POLICYHOLDERS_SCD2
    MODIFY COLUMN email SET MASKING POLICY INSURANCE_DB.GOVERNANCE.MASK_EMAIL;
ALTER TABLE IF EXISTS INSURANCE_DB.STAGING.DIM_POLICYHOLDERS_SCD2
    MODIFY COLUMN phone SET MASKING POLICY INSURANCE_DB.GOVERNANCE.MASK_PHONE;
ALTER TABLE IF EXISTS INSURANCE_DB.STAGING.DIM_POLICYHOLDERS_SCD2
    MODIFY COLUMN iban  SET MASKING POLICY INSURANCE_DB.GOVERNANCE.MASK_IBAN;

ALTER TABLE IF EXISTS INSURANCE_DB.ANALYTICS.DIM_POLICYHOLDERS
    MODIFY COLUMN email SET MASKING POLICY INSURANCE_DB.GOVERNANCE.MASK_EMAIL;
ALTER TABLE IF EXISTS INSURANCE_DB.ANALYTICS.DIM_POLICYHOLDERS
    MODIFY COLUMN phone SET MASKING POLICY INSURANCE_DB.GOVERNANCE.MASK_PHONE;
ALTER TABLE IF EXISTS INSURANCE_DB.ANALYTICS.DIM_POLICYHOLDERS
    MODIFY COLUMN iban  SET MASKING POLICY INSURANCE_DB.GOVERNANCE.MASK_IBAN;

-- ============================================================================
-- Verification: Compare query output between INS_ANALYST and INS_PII_ADMIN
-- ============================================================================
-- USE ROLE INS_ANALYST;
-- SELECT policyholder_id, first_name, email, phone, iban
-- FROM INSURANCE_DB.ANALYTICS.DIM_POLICYHOLDERS
-- LIMIT 5;
-- Expected: email = '***@example-mail.eu', phone = '***-***-4821', iban = 'IE**************9012'
--
-- USE ROLE INS_PII_ADMIN;
-- SELECT policyholder_id, first_name, email, phone, iban
-- FROM INSURANCE_DB.ANALYTICS.DIM_POLICYHOLDERS
-- LIMIT 5;
-- Expected: full clear-text email, phone, and IBAN

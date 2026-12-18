-- SCD Type 2 Policyholder Dimension backed by dbt snapshots.
-- PII columns (email, phone, iban) are protected by Snowflake Dynamic Data Masking
-- policies defined in sql/05_dynamic_data_masking.sql.
{{ config(materialized='table') }}

SELECT
    dbt_scd_id                                       AS policyholder_sk,
    policyholder_id,
    first_name,
    last_name,
    email,
    phone,
    iban,
    date_of_birth,
    city,
    country_code,
    risk_tier,
    dbt_valid_from                                   AS valid_from,
    COALESCE(dbt_valid_to, TO_TIMESTAMP_NTZ('9999-12-31 23:59:59')) AS valid_to,
    (dbt_valid_to IS NULL)                           AS is_current
FROM {{ ref('snap_policyholders') }}

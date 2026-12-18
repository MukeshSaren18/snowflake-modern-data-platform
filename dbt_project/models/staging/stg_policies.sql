SELECT
    TRIM(policy_id)                   AS policy_id,
    TRIM(policyholder_id)             AS policyholder_id,
    TRIM(broker_id)                   AS broker_id,
    UPPER(TRIM(product_type))         AS product_type,
    UPPER(TRIM(policy_status))        AS policy_status,
    UPPER(TRIM(currency))             AS currency,
    sum_assured::NUMBER(14,2)         AS sum_assured,
    annual_premium::NUMBER(12,2)      AS annual_premium,
    start_date::DATE                  AS start_date,
    maturity_date::DATE               AS maturity_date,
    updated_at::TIMESTAMP_NTZ         AS updated_at
FROM {{ source('raw_insurance', 'policies_raw') }}
QUALIFY ROW_NUMBER() OVER (PARTITION BY policy_id ORDER BY updated_at DESC, _ingested_at DESC) = 1

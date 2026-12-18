SELECT
    TRIM(claim_id)                    AS claim_id,
    TRIM(policy_id)                   AS policy_id,
    TRIM(policyholder_id)             AS policyholder_id,
    UPPER(TRIM(claim_type))           AS claim_type,
    UPPER(TRIM(claim_status))         AS claim_status,
    claim_amount::NUMBER(14,2)        AS claim_amount,
    UPPER(TRIM(currency))             AS currency,
    claim_date::DATE                  AS claim_date,
    updated_at::TIMESTAMP_NTZ         AS updated_at
FROM {{ source('raw_insurance', 'claims_raw') }}
QUALIFY ROW_NUMBER() OVER (PARTITION BY claim_id ORDER BY updated_at DESC, _ingested_at DESC) = 1

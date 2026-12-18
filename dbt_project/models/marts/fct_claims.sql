{{
    config(
        materialized='incremental',
        unique_key='claim_id',
        incremental_strategy='merge',
        cluster_by=['claim_date', 'claim_status']
    )
}}

SELECT
    c.claim_id,
    c.policy_id,
    c.policyholder_id,
    p.broker_id,
    p.product_type,
    c.claim_type,
    c.claim_status,
    c.claim_amount,
    p.sum_assured,
    ROUND(c.claim_amount / NULLIF(p.sum_assured, 0), 4) AS claim_to_sum_assured_ratio,
    c.currency,
    c.claim_date,
    c.updated_at
FROM {{ ref('stg_claims') }} c
INNER JOIN {{ ref('dim_policies') }} p
    ON c.policy_id = p.policy_id

{% if is_incremental() %}
WHERE c.updated_at >= (SELECT COALESCE(MAX(updated_at), '1900-01-01'::TIMESTAMP_NTZ) FROM {{ this }})
{% endif %}

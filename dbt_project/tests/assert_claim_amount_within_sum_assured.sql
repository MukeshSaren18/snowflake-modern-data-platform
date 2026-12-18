-- Singular data quality test: claim_amount must be > 0 and must not exceed sum_assured
SELECT
    claim_id,
    policy_id,
    claim_amount,
    sum_assured
FROM {{ ref('fct_claims') }}
WHERE claim_amount <= 0
   OR claim_amount > sum_assured

{{ config(materialized='table') }}

SELECT
    b.broker_id,
    b.broker_name,
    b.region,
    b.country_code,
    p.product_type,
    COUNT(DISTINCT p.policy_id)                                            AS total_policies,
    SUM(p.annual_premium)                                                  AS total_annual_premium_eur,
    COUNT(DISTINCT c.claim_id)                                             AS total_claims,
    COALESCE(SUM(c.claim_amount), 0)                                       AS total_claim_amount_eur,
    COALESCE(SUM(CASE WHEN c.claim_status = 'PAID' THEN c.claim_amount ELSE 0 END), 0) AS paid_claim_amount_eur,
    ROUND(
        COALESCE(SUM(c.claim_amount), 0) / NULLIF(SUM(p.annual_premium), 0),
        4
    )                                                                      AS claims_to_premium_ratio
FROM {{ ref('dim_brokers') }} b
LEFT JOIN {{ ref('dim_policies') }} p
    ON b.broker_id = p.broker_id
LEFT JOIN {{ ref('fct_claims') }} c
    ON p.policy_id = c.policy_id
GROUP BY 1, 2, 3, 4, 5

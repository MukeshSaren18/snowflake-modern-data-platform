-- Singular data quality test: policy maturity_date must be strictly after start_date
SELECT
    policy_id,
    start_date,
    maturity_date
FROM {{ ref('dim_policies') }}
WHERE maturity_date <= start_date

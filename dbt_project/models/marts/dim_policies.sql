{{ config(materialized='table') }}

SELECT
    p.policy_id,
    p.policyholder_id,
    p.broker_id,
    p.product_type,
    p.policy_status,
    p.currency,
    p.sum_assured,
    p.annual_premium,
    p.start_date,
    p.maturity_date,
    DATEDIFF('year', p.start_date, p.maturity_date) AS policy_term_years,
    p.updated_at
FROM {{ ref('stg_policies') }} p

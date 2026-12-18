{{ config(materialized='table') }}

SELECT
    broker_id,
    broker_name,
    region,
    country_code,
    commission_rate,
    is_active,
    updated_at
FROM {{ ref('stg_brokers') }}

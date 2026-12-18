SELECT
    TRIM(broker_id)                   AS broker_id,
    TRIM(broker_name)                 AS broker_name,
    TRIM(region)                      AS region,
    UPPER(TRIM(country_code))         AS country_code,
    commission_rate::NUMBER(6,4)      AS commission_rate,
    (UPPER(active_flag) = 'Y')        AS is_active,
    updated_at::TIMESTAMP_NTZ         AS updated_at
FROM {{ source('raw_insurance', 'brokers_raw') }}
QUALIFY ROW_NUMBER() OVER (PARTITION BY broker_id ORDER BY updated_at DESC, _ingested_at DESC) = 1

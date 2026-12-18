SELECT
    TRIM(policyholder_id)             AS policyholder_id,
    TRIM(first_name)                  AS first_name,
    TRIM(last_name)                   AS last_name,
    LOWER(TRIM(email))                AS email,
    TRIM(phone)                       AS phone,
    UPPER(TRIM(iban))                 AS iban,
    date_of_birth::DATE               AS date_of_birth,
    TRIM(city)                        AS city,
    UPPER(TRIM(country_code))         AS country_code,
    UPPER(TRIM(risk_tier))            AS risk_tier,
    updated_at::TIMESTAMP_NTZ         AS updated_at
FROM {{ source('raw_insurance', 'policyholders_raw') }}
QUALIFY ROW_NUMBER() OVER (PARTITION BY policyholder_id ORDER BY updated_at DESC, _ingested_at DESC) = 1

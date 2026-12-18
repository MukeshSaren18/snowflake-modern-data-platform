{% snapshot snap_policyholders %}

{{
    config(
        target_schema='snapshots',
        unique_key='policyholder_id',
        strategy='check',
        check_cols=['email', 'phone', 'city', 'country_code', 'risk_tier'],
        invalidate_hard_deletes=True
    )
}}

SELECT
    policyholder_id,
    first_name,
    last_name,
    email,
    phone,
    iban,
    date_of_birth,
    city,
    country_code,
    risk_tier,
    updated_at
FROM {{ ref('stg_policyholders') }}

{% endsnapshot %}

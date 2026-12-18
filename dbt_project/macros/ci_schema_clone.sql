{% macro clone_analytics_to_ci(target_schema) %}
    {% set sql %}
        CREATE OR REPLACE SCHEMA INSURANCE_DB.{{ target_schema }}
            CLONE INSURANCE_DB.ANALYTICS
            COMMENT = 'Zero-copy clone created by GitHub Actions PR CI';
    {% endset %}
    {% do run_query(sql) %}
    {{ log("Cloned INSURANCE_DB.ANALYTICS -> INSURANCE_DB." ~ target_schema, info=True) }}
{% endmacro %}

{% macro drop_ci_schema(target_schema) %}
    {% set sql %}
        DROP SCHEMA IF EXISTS INSURANCE_DB.{{ target_schema }};
    {% endset %}
    {% do run_query(sql) %}
    {{ log("Dropped temporary CI schema INSURANCE_DB." ~ target_schema, info=True) }}
{% endmacro %}

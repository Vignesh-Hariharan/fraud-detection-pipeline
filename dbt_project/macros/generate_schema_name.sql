-- Use the folder's +schema as the exact schema name (RAW, MARTS) instead of
-- dbt's default <target>_<custom>, which the ML scripts don't read from.
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema }}
    {%- else -%}
        {{ custom_schema_name | trim | upper }}
    {%- endif -%}
{%- endmacro %}

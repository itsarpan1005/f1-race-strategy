{% test reconciles_with_parsed(model, parsed, key_columns) %}
{%- set cols = key_columns | join(', ') -%}
with expected as (
    select distinct {{ cols }}
    from {{ ref(parsed) }}
    where reject_reason is null
),
actual as (
    select {{ cols }} from {{ model }}
)
select 'missing_in_silver' as problem, to_json_string(t) as row_key
from (select * from expected except distinct select * from actual) as t
union all
select 'extra_in_silver' as problem, to_json_string(t) as row_key
from (select * from actual except distinct select * from expected) as t
{% endtest %}

{{ config(materialized='ephemeral') }}

{% set measures = ['air_temperature', 'humidity', 'pressure', 'rainfall',
                   'track_temperature', 'wind_direction', 'wind_speed'] %}

with unioned as (
    select 'bronze' as source_layer, raw_json, loaded_at from {{ source('bronze', 'weather') }}
    union all
    select 'raw' as source_layer, raw_json, loaded_at from {{ source('raw', 'weather') }}
),

parsed as (
    select
        source_layer,
        raw_json,
        loaded_at,
        to_hex(md5(raw_json)) as raw_hash,
        safe.parse_json(raw_json) as j
    from unioned
),

typed as (
    select
        source_layer,
        raw_json,
        loaded_at,
        raw_hash,
        j is null as is_invalid_json,
        safe_cast(json_value(j, '$.session_key') as int64) as session_key,
        safe_cast(json_value(j, '$.meeting_key') as int64) as meeting_key,
        safe_cast(json_value(j, '$.date') as timestamp) as date,
        {% for m in measures %}
        safe_cast(json_value(j, '$.{{ m }}') as float64) as {{ m }},
        {% endfor %}
        (
            false
            {% for m in measures %}
            or (json_value(j, '$.{{ m }}') is not null
                and safe_cast(json_value(j, '$.{{ m }}') as float64) is null)
            {% endfor %}
        ) as has_type_drift
    from parsed
)

select
    *,
    case
        when is_invalid_json then 'invalid_json'
        when session_key is null then 'bad_session_key'
        when date is null then 'bad_date'
        when has_type_drift then 'type_drift'
    end as reject_reason
from typed

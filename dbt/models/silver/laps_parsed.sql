{{ config(materialized='ephemeral') }}

{% set measures = ['lap_duration', 'duration_sector_1', 'duration_sector_2', 'duration_sector_3',
                   'i1_speed', 'i2_speed', 'st_speed'] %}

with unioned as (
    select 'bronze' as source_layer, raw_json, loaded_at from {{ source('bronze', 'laps') }}
    union all
    select 'raw' as source_layer, raw_json, loaded_at from {{ source('raw', 'laps') }}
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
        safe_cast(json_value(j, '$.driver_number') as int64) as driver_number,
        safe_cast(json_value(j, '$.lap_number') as int64) as lap_number,
        safe_cast(json_value(j, '$.date_start') as timestamp) as date_start,
        safe_cast(json_value(j, '$.is_pit_out_lap') as bool) as is_pit_out_lap,
        {% for m in measures %}
        safe_cast(json_value(j, '$.{{ m }}') as float64) as {{ m }},
        {% endfor %}
        (
            (json_value(j, '$.date_start') is not null
                and safe_cast(json_value(j, '$.date_start') as timestamp) is null)
            or (json_value(j, '$.is_pit_out_lap') is not null
                and safe_cast(json_value(j, '$.is_pit_out_lap') as bool) is null)
            {% for m in measures %}
            or (json_value(j, '$.{{ m }}') is not null
                and safe_cast(json_value(j, '$.{{ m }}') as float64) is null)
            {% endfor %}
        ) as has_type_drift
    from parsed
),

drivers as (
    select distinct
        safe_cast(source_session_key as int64) as session_key,
        safe_cast(json_value(raw_json, '$.driver_number') as int64) as driver_number
    from {{ source('bronze', 'drivers') }}
),

checked as (
    select t.*, d.driver_number is null as is_orphan
    from typed t
    left join drivers d
        on d.session_key = t.session_key
       and d.driver_number = t.driver_number
)

select
    *,
    case
        when is_invalid_json then 'invalid_json'
        when session_key is null or driver_number is null or lap_number is null then 'bad_key'
        when has_type_drift then 'type_drift'
        when lap_duration < 0 or duration_sector_1 < 0
          or duration_sector_2 < 0 or duration_sector_3 < 0 then 'negative_duration'
        when is_orphan then 'orphan_driver'
    end as reject_reason
from checked

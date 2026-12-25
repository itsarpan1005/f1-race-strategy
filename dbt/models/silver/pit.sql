{{ config(
    materialized='incremental',
    incremental_strategy='merge',
    unique_key=['session_key', 'driver_number', 'lap_number']
) }}

with candidates as (
    select p.*
    from {{ ref('pit_parsed') }} as p
    {% if is_incremental() %}
    left join {{ this }} as s
        on s.session_key = p.session_key and s.driver_number = p.driver_number and s.lap_number = p.lap_number
    {% endif %}
    where p.reject_reason is null
    {% if is_incremental() %}
      and (s.session_key is null or p.loaded_at > s.source_loaded_at)
    {% endif %}
),

ranked as (
    select
        *,
        row_number() over (
            partition by session_key, driver_number, lap_number
            order by loaded_at desc, raw_hash desc
        ) as rn
    from candidates
)

select
    session_key,
    meeting_key,
    driver_number,
    lap_number,
    date,
    lane_duration,
    stop_duration,
    source_layer,
    loaded_at as source_loaded_at,
    raw_hash as source_raw_hash
from ranked
where rn = 1

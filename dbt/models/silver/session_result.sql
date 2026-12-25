{{ config(materialized='table') }}

with typed as (
  select
    safe_cast(json_value(raw_json, '$.session_key') as int64)     as session_key,
    safe_cast(json_value(raw_json, '$.meeting_key') as int64)     as meeting_key,
    safe_cast(json_value(raw_json, '$.driver_number') as int64)   as driver_number,
    safe_cast(json_value(raw_json, '$.position') as int64)        as finish_position,
    safe_cast(json_value(raw_json, '$.number_of_laps') as int64)  as number_of_laps,
    safe_cast(json_value(raw_json, '$.points') as float64)        as points,
    safe_cast(json_value(raw_json, '$.duration') as float64)      as duration_s,
    json_value(raw_json, '$.gap_to_leader')                       as gap_raw,
    coalesce(safe_cast(json_value(raw_json, '$.dnf') as bool), false) as dnf,
    coalesce(safe_cast(json_value(raw_json, '$.dns') as bool), false) as dns,
    coalesce(safe_cast(json_value(raw_json, '$.dsq') as bool), false) as dsq
  from {{ source('bronze_static', 'session_result') }}
),

parsed as (
  select
    *,
    safe_cast(gap_raw as float64) as gap_to_leader_s,
    safe_cast(regexp_extract(gap_raw, r'^\+(\d+) LAPS?$') as int64) as laps_behind
  from typed
)

select
  session_key, meeting_key, driver_number,
  finish_position, number_of_laps, points,
  duration_s,                       -- race time: lead-lap finishers only
  gap_to_leader_s,                  -- seconds: lead-lap finishers only
  case when gap_to_leader_s is not null then 0 else laps_behind end as laps_down,
  dnf, dns, dsq,
  case
    when dsq then 'dsq'
    when dns then 'dns'
    when dnf then 'dnf'
    when laps_behind > 0 then 'lapped'
    else 'finished'
  end as result_status
from parsed

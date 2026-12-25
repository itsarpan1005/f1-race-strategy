{{ config(materialized='table') }}

-- The Qualifying grid has 480 rows but the race has 479 drivers: meeting 1262
-- (Barcelona) driver 18 qualified but is not in drivers and has no laps or pits.
-- The inner join to drivers drops that orphan. Sprint Qualifying grids are
-- excluded, because meeting_key + driver_number would otherwise fan out.

with grid as (
  select
    safe_cast(json_value(raw_json, '$.session_key') as int64)    as quali_session_key,
    safe_cast(json_value(raw_json, '$.meeting_key') as int64)    as meeting_key,
    safe_cast(json_value(raw_json, '$.driver_number') as int64)  as driver_number,
    safe_cast(json_value(raw_json, '$.position') as int64)       as grid_position,
    safe_cast(json_value(raw_json, '$.lap_duration') as float64) as quali_lap_duration
  from {{ source('bronze_static', 'starting_grid') }}
),

quali_sessions as (
  select safe_cast(json_value(raw_json, '$.session_key') as int64) as session_key
  from {{ source('bronze_static', 'sessions') }}
  where json_value(raw_json, '$.session_name') = 'Qualifying'
)

select
  r.session_key,                    -- the RACE session
  g.meeting_key,
  g.driver_number,
  g.grid_position,
  g.quali_lap_duration,
  g.quali_session_key
from grid g
join quali_sessions q on q.session_key = g.quali_session_key
join {{ ref('race_sessions') }} r on r.meeting_key = g.meeting_key
join {{ ref('drivers') }} d
  on d.session_key = r.session_key and d.driver_number = g.driver_number

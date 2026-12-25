-- Grain: one row per driver per race (session_key, driver_number).

with lap_stats as (
  select
    session_key, driver_number,
    count(*)        as laps_recorded,
    max(lap_number) as max_lap_recorded
  from {{ ref('laps') }}
  group by 1, 2
),

base as (
  select
    d.session_key,
    d.meeting_key,
    d.driver_number,
    d.name_acronym,
    d.full_name,
    d.team_name,
    d.team_colour,
    rs.meeting_name,
    rs.circuit_key,
    rs.circuit_short_name,
    rs.country_name,
    rs.location,
    rs.year,
    rs.date_start                 as race_date_start,
    g.grid_position,
    g.quali_lap_duration          as quali_lap_duration_s,
    r.finish_position,
    r.result_status,
    r.number_of_laps,
    r.laps_down,
    r.points,
    r.duration_s                  as race_duration_s,
    r.gap_to_leader_s,
    coalesce(ls.laps_recorded, 0)    as laps_recorded,
    coalesce(ls.max_lap_recorded, 0) as max_lap_recorded,
    d.session_key = {{ var('replay_session_key', 9947) }} as is_holdout_race
  from {{ ref('drivers') }} d
  join {{ ref('race_sessions') }} rs
    on rs.session_key = d.session_key
  left join {{ ref('starting_grid') }} g
    on g.session_key = d.session_key and g.driver_number = d.driver_number
  left join {{ ref('session_result') }} r
    on r.session_key = d.session_key and r.driver_number = d.driver_number
  left join lap_stats ls
    on ls.session_key = d.session_key and ls.driver_number = d.driver_number
),

covered as (
  select
    *,
    safe_divide(
      sum(laps_recorded)    over (partition by session_key),
      sum(max_lap_recorded) over (partition by session_key)) as session_lap_coverage
  from base
)

select
  *,
  coalesce(session_lap_coverage >= {{ var('min_lap_coverage', 0.9) }}, false)
    as has_reliable_lap_data
from covered

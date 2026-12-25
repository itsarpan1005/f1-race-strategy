-- Grain: one row per driver per race (session_key, driver_number).
-- Strategy cost = pit lane time (lane_duration); crew performance = stop_duration.
-- Crew timing is only comparable in races with enough timed stops (has_reliable_pit_timing).

with pit_agg as (
  select
    session_key,
    driver_number,
    count(*)                                  as n_stops,
    countif(stop_duration is not null)        as stops_with_timing,
    sum(lane_duration)                        as total_pit_lane_s,
    avg(stop_duration)                        as avg_stop_duration_s,
    min(stop_duration)                        as best_stop_duration_s,
    min(lap_number)                           as first_stop_lap,
    max(lap_number)                           as last_stop_lap,
    array_agg(lap_number order by lap_number) as stop_laps
  from {{ ref('pit') }}
  group by 1, 2
),

pace as (
  select distinct
    session_key,
    driver_number,
    percentile_cont(lap_duration, 0.5) over (partition by session_key, driver_number) as median_clean_lap_s,
    count(*) over (partition by session_key, driver_number)                          as clean_laps
  from {{ ref('fct_laps') }}
  where is_clean_lap
),

base as (
  select
    d.session_key,
    d.meeting_key,
    d.driver_number,
    d.name_acronym,
    d.team_name,
    d.meeting_name,
    d.circuit_short_name,
    d.country_name,
    d.year,
    d.grid_position,
    d.finish_position,
    d.result_status,
    d.points,
    d.is_holdout_race,
    d.has_reliable_lap_data,
    d.grid_position - d.finish_position           as positions_gained,
    coalesce(p.n_stops, 0)                        as n_stops,
    concat(cast(coalesce(p.n_stops, 0) as string), '-stop') as strategy_label,
    coalesce(p.stops_with_timing, 0)              as stops_with_timing,
    p.total_pit_lane_s,
    p.avg_stop_duration_s,
    p.best_stop_duration_s,
    p.first_stop_lap,
    p.last_stop_lap,
    p.stop_laps,
    pc.median_clean_lap_s,
    coalesce(pc.clean_laps, 0)                    as clean_laps
  from {{ ref('dim_session_driver') }} d
  left join pit_agg p
    on p.session_key = d.session_key and p.driver_number = d.driver_number
  left join pace pc
    on pc.session_key = d.session_key and pc.driver_number = d.driver_number
),

covered as (
  select
    *,
    safe_divide(
      sum(stops_with_timing) over (partition by session_key),
      sum(n_stops)           over (partition by session_key)) as pit_timing_coverage
  from base
)

select
  *,
  coalesce(pit_timing_coverage >= {{ var('min_pit_timing_coverage', 0.8) }}, false)
    as has_reliable_pit_timing
from covered

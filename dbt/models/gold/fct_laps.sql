-- Grain: one row per driver per lap per race (session_key, driver_number, lap_number).
-- In races where lap rows are incomplete (has_reliable_lap_data = false, currently
-- only Miami 10033) position and gap fields are null and is_clean_lap is false.
-- Gold is materialized as a table via dbt_project.yml.

with laps as (
  select * except (source_layer, source_loaded_at, source_raw_hash)
  from {{ ref('laps') }}
),

pit as (
  select
    session_key, driver_number, lap_number,
    lane_duration as pit_lane_duration,
    stop_duration as pit_stop_duration
  from {{ ref('pit') }}
),

joined as (
  select
    l.*,
    p.lap_number is not null as is_pit_in_lap,
    p.pit_lane_duration,
    p.pit_stop_duration,
    d.team_name,
    d.is_holdout_race,
    d.has_reliable_lap_data
  from laps l
  left join pit p
    using (session_key, driver_number, lap_number)
  left join {{ ref('dim_session_driver') }} d
    using (session_key, driver_number)
),

staged as (
  select
    *,
    1 + coalesce(
          sum(cast(is_pit_in_lap as int64)) over (
            partition by session_key, driver_number
            order by lap_number
            rows between unbounded preceding and 1 preceding),
          0) as stint_number
  from joined
)

select
  *,
  row_number() over (
    partition by session_key, driver_number, stint_number
    order by lap_number) as stint_lap,

  case when has_reliable_lap_data and lap_end_time is not null then
    rank() over (
      partition by session_key, lap_number
      order by lap_end_time nulls last)
  end as position_on_lap,

  case when has_reliable_lap_data then
    timestamp_diff(
      lap_end_time,
      min(lap_end_time) over (partition by session_key, lap_number),
      microsecond) / 1e6
  end as gap_to_leader_s,

  case when has_reliable_lap_data then
    timestamp_diff(
      lap_end_time,
      lag(lap_end_time) over (
        partition by session_key, lap_number
        order by lap_end_time nulls last),
      microsecond) / 1e6
  end as gap_to_ahead_s,

  (has_reliable_lap_data
   and lap_duration is not null
   and lap_number > 1
   and not is_pit_in_lap
   and not coalesce(is_pit_out_lap, false)) as is_clean_lap
from staged

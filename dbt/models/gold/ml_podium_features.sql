with race_length as (
    select session_key, max(lap_number) as total_laps
    from {{ ref('fct_laps') }}
    group by session_key
)

select
    f.session_key,
    f.driver_number,
    f.lap_number as snapshot_lap,
    f.lap_number / r.total_laps as race_progress,
    f.position_on_lap,
    f.gap_to_leader_s,
    f.gap_to_ahead_s,
    f.stint_number - 1 as stops_so_far,
    f.stint_lap,
    f.is_pit_in_lap,
    d.grid_position,
    d.team_name,
    coalesce(d.finish_position <= 3, false) as is_podium,
    d.is_holdout_race
from {{ ref('fct_laps') }} as f
inner join race_length as r
    on f.session_key = r.session_key
inner join {{ ref('dim_session_driver') }} as d
    on f.session_key = d.session_key and f.driver_number = d.driver_number
where mod(f.lap_number, 5) = 0
  and d.has_reliable_lap_data
  and f.position_on_lap is not null

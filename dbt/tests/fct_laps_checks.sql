-- Returns violating rows; passes when it returns zero rows.

select 'row_count_differs_from_silver_laps' as problem
from (select 1)
where (select count(*) from {{ ref('fct_laps') }})
   != (select count(*) from {{ ref('laps') }})

union all
-- Pit rows with no lap row are only tolerated in races flagged as unreliable (Miami 10033).
select 'unmatched_pit_row_in_reliable_race'
from {{ ref('pit') }} p
left join {{ ref('fct_laps') }} f
  on f.session_key = p.session_key
 and f.driver_number = p.driver_number
 and f.lap_number = p.lap_number
join {{ ref('dim_session_driver') }} d
  on d.session_key = p.session_key
 and d.driver_number = p.driver_number
where f.lap_number is null
  and d.has_reliable_lap_data

union all
select 'negative_gap'
from {{ ref('fct_laps') }}
where gap_to_leader_s < 0 or gap_to_ahead_s < 0

union all
select 'gap_or_position_present_in_unreliable_race'
from {{ ref('fct_laps') }}
where not has_reliable_lap_data
  and (position_on_lap is not null
       or gap_to_leader_s is not null
       or gap_to_ahead_s is not null)

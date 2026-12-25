-- Returns violating rows; the test passes when this returns zero rows.

select 'result_without_driver' as problem, r.session_key, r.driver_number
from {{ ref('session_result') }} r
left join {{ ref('drivers') }} d using (session_key, driver_number)
where d.driver_number is null

union all
select 'driver_without_result', d.session_key, d.driver_number
from {{ ref('drivers') }} d
left join {{ ref('session_result') }} r using (session_key, driver_number)
where r.driver_number is null

union all
select 'driver_without_grid', d.session_key, d.driver_number
from {{ ref('drivers') }} d
left join {{ ref('starting_grid') }} g using (session_key, driver_number)
where g.driver_number is null

union all
select 'finished_missing_time_or_position', session_key, driver_number
from {{ ref('session_result') }}
where result_status = 'finished'
  and (duration_s is null or finish_position is null)

union all
select 'lapped_inconsistent', session_key, driver_number
from {{ ref('session_result') }}
where result_status = 'lapped'
  and (duration_s is not null or laps_down is null or laps_down < 1)

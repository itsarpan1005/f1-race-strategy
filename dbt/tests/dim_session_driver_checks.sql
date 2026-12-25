-- Returns violating rows; passes when it returns zero rows.

select 'row_count_differs_from_drivers' as problem
from (select 1)
where (select count(*) from {{ ref('dim_session_driver') }})
   != (select count(*) from {{ ref('drivers') }})

union all
select 'not_exactly_one_holdout_race'
from (select 1)
where (select count(distinct session_key)
       from {{ ref('dim_session_driver') }}
       where is_holdout_race) != 1

union all
-- Known exception: only Miami (10033) has incomplete lap rows.
select 'unexpected_number_of_unreliable_lap_races'
from (select 1)
where (select count(distinct session_key)
       from {{ ref('dim_session_driver') }}
       where not has_reliable_lap_data) != 1

-- Returns violating rows; passes when it returns zero rows.

select 'row_count_differs_from_dim' as problem
from (select 1)
where (select count(*) from {{ ref('mart_race_strategy') }})
   != (select count(*) from {{ ref('dim_session_driver') }})

union all
select 'stops_do_not_reconcile_with_silver_pit'
from (select 1)
where (select sum(n_stops) from {{ ref('mart_race_strategy') }})
   != (select count(*) from {{ ref('pit') }})

union all
select 'timed_stops_exceed_stops'
from {{ ref('mart_race_strategy') }}
where stops_with_timing > n_stops

union all
-- Known exceptions: Australia (9693) and Canada (9963) have too many missing stop_duration values.
select 'unexpected_pit_timing_unreliable_races'
from (select 1)
where coalesce(
        (select to_json_string(array_agg(distinct session_key order by session_key))
         from {{ ref('mart_race_strategy') }}
         where not has_reliable_pit_timing),
        '') != '[9693,9963]'

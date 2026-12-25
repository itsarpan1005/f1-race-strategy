-- lap_end_time must be null exactly when date_start or lap_duration is null
select session_key, driver_number, lap_number
from {{ ref('laps') }}
where (lap_end_time is null) != (date_start is null or lap_duration is null)

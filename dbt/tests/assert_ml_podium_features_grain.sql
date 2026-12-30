select session_key, driver_number, snapshot_lap
from {{ ref('ml_podium_features') }}
group by 1, 2, 3
having count(*) > 1

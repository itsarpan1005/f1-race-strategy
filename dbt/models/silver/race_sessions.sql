{{ config(materialized='table') }}

with sessions as (
  select
    safe_cast(json_value(raw_json, '$.session_key') as int64)  as session_key,
    safe_cast(json_value(raw_json, '$.meeting_key') as int64)  as meeting_key,
    json_value(raw_json, '$.session_name')                     as session_name,
    safe_cast(json_value(raw_json, '$.date_start') as timestamp) as date_start,
    safe_cast(json_value(raw_json, '$.date_end') as timestamp)   as date_end,
    json_value(raw_json, '$.circuit_short_name')               as circuit_short_name,
    json_value(raw_json, '$.country_name')                     as country_name,
    json_value(raw_json, '$.location')                         as location,
    safe_cast(json_value(raw_json, '$.year') as int64)         as year
  from {{ source('bronze_static', 'sessions') }}
),

meetings as (
  select
    safe_cast(json_value(raw_json, '$.meeting_key') as int64)  as meeting_key,
    json_value(raw_json, '$.meeting_name')                     as meeting_name,
    safe_cast(json_value(raw_json, '$.circuit_key') as int64)  as circuit_key
  from {{ source('bronze_static', 'meetings') }}
)

select
  s.session_key,
  s.meeting_key,
  m.meeting_name,
  m.circuit_key,
  s.circuit_short_name,
  s.country_name,
  s.location,
  s.date_start,
  s.date_end,
  s.year
from sessions s
join meetings m using (meeting_key)
where s.session_name = 'Race'

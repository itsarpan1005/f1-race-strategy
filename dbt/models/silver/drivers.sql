{{ config(materialized='table') }}

select
  safe_cast(json_value(raw_json, '$.session_key') as int64)    as session_key,
  safe_cast(json_value(raw_json, '$.meeting_key') as int64)    as meeting_key,
  safe_cast(json_value(raw_json, '$.driver_number') as int64)  as driver_number,
  json_value(raw_json, '$.name_acronym')                       as name_acronym,
  json_value(raw_json, '$.full_name')                          as full_name,
  json_value(raw_json, '$.team_name')                          as team_name,
  json_value(raw_json, '$.team_colour')                        as team_colour
from {{ source('bronze', 'drivers') }}

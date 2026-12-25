{{ config(materialized='table') }}

select source_layer, reject_reason, loaded_at, raw_hash, raw_json
from {{ ref('laps_parsed') }}
where reject_reason is not null

CREATE VIEW `chernobyl-animal-farm.gold.rpt_strategy`
AS SELECT
  * EXCEPT (stop_laps, median_clean_lap_s),
  -- Data Studio can't read arrays, so turn the list into text
  ARRAY_TO_STRING(ARRAY(
    SELECT CAST(lap AS STRING) FROM UNNEST(stop_laps) AS lap ORDER BY lap
  ), ', ') AS stop_laps,
  IF(has_reliable_lap_data, median_clean_lap_s, NULL) AS median_clean_lap_s
FROM `chernobyl-animal-farm.gold.mart_race_strategy`;

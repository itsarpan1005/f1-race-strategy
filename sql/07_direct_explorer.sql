-- Optional independent rebuild of page 2 using dbt gold alone.
-- Compare against 03. A stop without a matching lap will be absent from fct_laps.
-- This is NOT the installed query or the deployed definition of an rpt_* object.
WITH strategy AS (
 SELECT * FROM `chernobyl-animal-farm.gold.mart_race_strategy` WHERE year = 2025
), crews AS (
 SELECT DISTINCT s.session_key, s.team_name,
  PERCENTILE_CONT(CAST(p.pit_stop_duration AS FLOAT64), 0.5)
  OVER (PARTITION BY s.session_key, s.team_name) AS median_s
 FROM `chernobyl-animal-farm.gold.fct_laps` AS p
 JOIN strategy AS s USING (session_key, driver_number)
 WHERE s.has_reliable_pit_timing AND p.pit_stop_duration > 0
)
SELECT IF(s.session_key = 9947, 'British Grand Prix', s.meeting_name) AS Race,
 s.name_acronym AS Driver, s.team_name AS Team,
 s.grid_position AS Grid, s.finish_position AS Finish,
 s.positions_gained AS Gain, s.n_stops AS Stops,
 ROUND(IF(s.has_reliable_lap_data, s.median_clean_lap_s, NULL), 2) AS Pace,
 ROUND(IF(s.has_reliable_pit_timing, c.median_s, NULL), 3) AS Seconds,
 s.strategy_label AS Strategy, s.result_status AS Status
FROM strategy AS s
LEFT JOIN crews AS c USING (session_key, team_name)
ORDER BY Race, Gain DESC;

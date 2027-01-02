CREATE VIEW `chernobyl-animal-farm.gold.rpt_pit_stops`
AS SELECT
  f.session_key, r.meeting_name, f.driver_number, r.name_acronym,
  f.team_name, f.lap_number, f.pit_stop_duration, f.pit_lane_duration
FROM `chernobyl-animal-farm.gold.fct_laps` AS f
JOIN `chernobyl-animal-farm.gold.mart_race_strategy` AS r
  ON f.session_key = r.session_key AND f.driver_number = r.driver_number
WHERE r.has_reliable_pit_timing
  AND f.pit_stop_duration IS NOT NULL;

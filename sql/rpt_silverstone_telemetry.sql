CREATE VIEW `chernobyl-animal-farm.gold.rpt_silverstone_telemetry` AS
SELECT f.lap_number AS lap, d.name_acronym AS driver,
  f.position_on_lap AS pos, f.stint_number AS stint,
  ROUND(f.lap_duration,3) AS lap_s,
  ROUND(f.duration_sector_1,3) AS s1,
  ROUND(f.duration_sector_2,3) AS s2,
  ROUND(f.duration_sector_3,3) AS s3,
  f.st_speed AS speed_kmh,
  ROUND(f.gap_to_leader_s,2) AS gap_s,
  ROUND(f.gap_to_ahead_s,2) AS ahead_s,
  IF(r.has_reliable_pit_timing,f.pit_stop_duration,NULL) AS pit_s,
  IF(f.is_pit_in_lap,'IN',IF(f.is_pit_out_lap,'OUT',NULL)) AS pit,
  w.track_temperature AS track_c, w.air_temperature AS air_c,
  CASE WHEN w.rainfall > 0 THEN 'Rain' WHEN w.rainfall = 0 THEN 'Dry' END AS weather,
  ROUND(100*p.podium_probability,1) AS podium_pct
FROM `chernobyl-animal-farm.gold.fct_laps` f
JOIN `chernobyl-animal-farm.gold.dim_session_driver` d USING(session_key,driver_number)
JOIN `chernobyl-animal-farm.gold.mart_race_strategy` r USING(session_key,driver_number)
LEFT JOIN `chernobyl-animal-farm.gold.rpt_podium_replay` p
  ON p.session_key=f.session_key AND p.driver_number=f.driver_number AND p.snapshot_lap=f.lap_number
LEFT JOIN `chernobyl-animal-farm.silver.weather` w
  ON w.session_key=f.session_key AND w.date BETWEEN TIMESTAMP_SUB(f.lap_end_time, INTERVAL 5 MINUTE) AND f.lap_end_time
WHERE f.session_key=9947 AND d.has_reliable_lap_data
QUALIFY ROW_NUMBER() OVER(PARTITION BY f.session_key,f.driver_number,f.lap_number ORDER BY w.date DESC)=1;

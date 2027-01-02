-- Read-only checks. Run separately from any CREATE VIEW statement.
WITH coverage AS (
  SELECT session_key, COUNT(*) AS drivers, COUNT(DISTINCT driver_number) AS distinct_drivers,
         COUNTIF(has_reliable_lap_data IS NOT TRUE) AS lap_exclusions,
         COUNTIF(is_holdout_race IS TRUE) AS holdout_rows
  FROM `chernobyl-animal-farm.gold.dim_session_driver`
  GROUP BY session_key
), strategies AS (
  SELECT session_key, COUNT(*) AS strategies, COUNT(DISTINCT driver_number) AS strategy_drivers,
         COUNTIF(has_reliable_pit_timing IS NOT TRUE) AS pit_exclusions
  FROM `chernobyl-animal-farm.gold.mart_race_strategy`
  GROUP BY session_key
)
SELECT COUNT(*) AS races, COUNTIF(drivers != distinct_drivers) AS races_with_duplicate_drivers,
       COUNTIF(strategies IS NULL OR drivers IS NULL OR strategies != drivers OR strategy_drivers != strategies) AS check_strategy_grain,
       ARRAY_AGG(IF(holdout_rows > 0,session_key,NULL) IGNORE NULLS ORDER BY session_key) AS holdouts,
       ARRAY_AGG(IF(lap_exclusions > 0,session_key,NULL) IGNORE NULLS ORDER BY session_key) AS incomplete_laps,
       ARRAY_AGG(IF(pit_exclusions > 0,session_key,NULL) IGNORE NULLS ORDER BY session_key) AS unreliable_pits
FROM coverage FULL JOIN strategies USING(session_key);

SELECT d.is_holdout_race, COUNT(DISTINCT f.session_key) AS races, COUNT(*) AS feature_rows,
       COUNTIF(d.session_key IS NULL OR d.has_reliable_lap_data IS NOT TRUE) AS invalid_rows
FROM `chernobyl-animal-farm.gold.ml_podium_features` f
LEFT JOIN `chernobyl-animal-farm.gold.dim_session_driver` d USING(session_key,driver_number)
GROUP BY d.is_holdout_race;

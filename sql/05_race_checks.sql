-- Read only. Return issues with the report keys or race selection. Expect zero rows.
WITH strategy AS (
  SELECT *, IF(session_key = 9947, 'British Grand Prix', meeting_name) AS race_label
  FROM `chernobyl-animal-farm.gold.rpt_strategy` WHERE year = 2025
), issues AS (
  SELECT 'duplicate driver' AS problem, CAST(session_key AS STRING) AS detail
  FROM strategy GROUP BY session_key, driver_number HAVING COUNT(*) > 1
  UNION ALL
  SELECT 'ambiguous dropdown', race_label
  FROM strategy GROUP BY race_label HAVING COUNT(DISTINCT session_key) > 1 OR race_label IS NULL
  UNION ALL
  SELECT 'session count', CAST(COUNT(DISTINCT session_key) AS STRING)
  FROM strategy HAVING COUNT(DISTINCT session_key) != 24
  UNION ALL
  SELECT 'coverage', CAST(session_key AS STRING)
  FROM strategy
  WHERE has_reliable_lap_data IS DISTINCT FROM (session_key != 10033)
     OR has_reliable_pit_timing IS DISTINCT FROM (session_key NOT IN (9693,9963))
)
SELECT DISTINCT * FROM issues ORDER BY 1, 2;

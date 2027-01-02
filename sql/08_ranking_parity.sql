-- Compare the deployed flags against the evaluator for every driver and checkpoint.
WITH picks AS (
  SELECT *,
    ROW_NUMBER() OVER (PARTITION BY session_key, snapshot_lap ORDER BY position_on_lap, driver_number) <= 3 AS eval_baseline,
    ROW_NUMBER() OVER (PARTITION BY session_key, snapshot_lap ORDER BY podium_probability DESC, driver_number) <= 3 AS eval_model
  FROM `chernobyl-animal-farm.gold.rpt_podium_replay`
)
SELECT COUNT(DISTINCT session_key) AS races,
  COUNT(DISTINCT snapshot_lap) AS checkpoints,
  COUNT(*) AS driver_rows,
  COUNTIF(is_baseline_top3 != eval_baseline OR is_model_top3 != eval_model) AS mismatches,
  COUNTIF(is_model_top3 AND is_podium) AS model_hits,
  COUNTIF(is_baseline_top3 AND is_podium) AS baseline_hits
FROM picks;

-- BigQuery console. Compare this result with page 1 after a refresh.
WITH checkpoints AS (
  SELECT p.snapshot_lap,
         COUNT(*) AS drivers,
         COUNT(DISTINCT p.driver_number) AS unique_drivers,
         COUNTIF(p.is_model_top3) AS model_picks,
         COUNTIF(p.is_baseline_top3) AS baseline_picks,
         COUNTIF(p.is_model_top3 AND p.is_podium) AS model_hits,
         COUNTIF(p.is_baseline_top3 AND p.is_podium) AS baseline_hits,
         COUNTIF(p.podium_probability IS NULL OR NOT (p.podium_probability BETWEEN 0 AND 1)) AS bad_scores
  FROM `chernobyl-animal-farm.gold.rpt_podium_replay` AS p
  JOIN `chernobyl-animal-farm.gold.dim_session_driver` AS d USING (session_key, driver_number)
  WHERE p.session_key = 9947 AND d.has_reliable_lap_data
  GROUP BY p.snapshot_lap
)
SELECT COUNT(*) AS checkpoints, SUM(drivers) AS rows_scored, SUM(bad_scores) AS bad_scores,
       COUNTIF(drivers != unique_drivers OR model_picks != 3 OR baseline_picks != 3) AS bad_checkpoints,
       ARRAY_AGG(snapshot_lap ORDER BY snapshot_lap) AS laps,
       ARRAY_AGG(IF(model_hits != baseline_hits, snapshot_lap, NULL) IGNORE NULLS ORDER BY snapshot_lap) AS different_hit_counts,
       SUM(model_hits) AS model_hits, SUM(model_picks) AS model_picks,
       SUM(baseline_hits) AS baseline_hits, SUM(baseline_picks) AS baseline_picks,
       ROUND(SAFE_DIVIDE(SUM(model_hits), SUM(model_picks)), 3) AS model_p3,
       ROUND(SAFE_DIVIDE(SUM(baseline_hits), SUM(baseline_picks)), 3) AS baseline_p3
FROM checkpoints;

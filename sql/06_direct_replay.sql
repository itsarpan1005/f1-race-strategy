-- Optional independent rebuild of page 1 from dbt gold and BQML.
-- This is NOT the installed custom query or a claim about deployed view definitions.
-- Read only. ML.PREDICT runs inference and consumes BigQuery resources.
WITH scored AS (
 SELECT session_key, snapshot_lap, driver_number, position_on_lap, is_podium,
   (SELECT prob FROM UNNEST(predicted_is_podium_probs)
    WHERE CAST(label AS STRING) = 'true') AS podium_probability
 FROM ML.PREDICT(MODEL `chernobyl-animal-farm.gold.podium_model`,
   (SELECT * FROM `chernobyl-animal-farm.gold.ml_podium_features` WHERE session_key = 9947))
), replay AS (
 SELECT *,
  ROW_NUMBER() OVER (PARTITION BY session_key, snapshot_lap
    ORDER BY podium_probability DESC, driver_number) <= 3 AS is_model_top3,
  ROW_NUMBER() OVER (PARTITION BY session_key, snapshot_lap
    ORDER BY position_on_lap, driver_number) <= 3 AS is_baseline_top3
 FROM scored
)
SELECT FORMAT('L%02d', p.snapshot_lap) AS Lap,
 ROUND(100 * MAX(IF(p.driver_number = 27, p.podium_probability, NULL)), 1) AS Hulkenberg,
 ROUND(100 * MAX(IF(p.driver_number = 44, p.podium_probability, NULL)), 1) AS Hamilton,
 COUNTIF(p.is_model_top3 AND p.is_podium) AS Model,
 COUNTIF(p.is_baseline_top3 AND p.is_podium) AS Baseline
FROM replay AS p
JOIN `chernobyl-animal-farm.gold.dim_session_driver` AS d USING (session_key, driver_number)
WHERE p.session_key = 9947 AND d.has_reliable_lap_data
GROUP BY p.snapshot_lap
ORDER BY Lap;

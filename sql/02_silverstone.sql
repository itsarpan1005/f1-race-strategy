SELECT FORMAT('L%02d', p.snapshot_lap) AS Lap,
 ROUND(100 * MAX(IF(p.driver_number = 27, p.podium_probability, NULL)), 1) AS Hulkenberg,
 ROUND(100 * MAX(IF(p.driver_number = 44, p.podium_probability, NULL)), 1) AS Hamilton,
 COUNTIF(p.is_model_top3 AND p.is_podium) AS Model,
 COUNTIF(p.is_baseline_top3 AND p.is_podium) AS Baseline
FROM `chernobyl-animal-farm.gold.rpt_podium_replay` AS p
JOIN `chernobyl-animal-farm.gold.dim_session_driver` AS d USING (session_key, driver_number)
WHERE p.session_key = 9947 AND d.has_reliable_lap_data
GROUP BY p.snapshot_lap

CREATE VIEW `chernobyl-animal-farm.gold.rpt_podium_replay`
AS WITH scored AS (
  SELECT
    session_key, driver_number, snapshot_lap, position_on_lap, is_podium,
    (SELECT p.prob FROM UNNEST(predicted_is_podium_probs) AS p
     WHERE CAST(p.label AS STRING) = 'true') AS podium_probability
  FROM ML.PREDICT(
    MODEL `chernobyl-animal-farm.gold.podium_model`,
    (SELECT * FROM `chernobyl-animal-farm.gold.ml_podium_features`
     WHERE is_holdout_race))
)
SELECT
  s.*,
  d.name_acronym,
  d.team_name,
  ROW_NUMBER() OVER (
    PARTITION BY s.snapshot_lap
    ORDER BY s.podium_probability DESC, s.driver_number
  ) <= 3 AS is_model_top3,
  IFNULL(s.position_on_lap <= 3, FALSE) AS is_baseline_top3
FROM scored AS s
JOIN `chernobyl-animal-farm.gold.dim_session_driver` AS d
  ON s.session_key = d.session_key AND s.driver_number = d.driver_number;

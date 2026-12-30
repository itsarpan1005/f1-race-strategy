with races as (
  select session_key,
         mod(row_number() over (order by session_key), 5) = 0 as is_eval
  from `chernobyl-animal-farm.gold.ml_podium_features`
  where not is_holdout_race
  group by session_key
),
scored as (
  select s.session_key, s.snapshot_lap, s.driver_number, s.position_on_lap, s.is_podium,
         if(s.is_holdout_race, 'holdout', 'validation') as split,
         (select prob from unnest(s.predicted_is_podium_probs)
          where cast(label as string) = 'true') as prob
  from ml.predict(model `chernobyl-animal-farm.gold.podium_model`,
                  table `chernobyl-animal-farm.gold.ml_podium_features`) as s
  left join races as r using (session_key)
  where s.is_holdout_race or r.is_eval
),
ranked as (
  select *,
    row_number() over (partition by session_key, snapshot_lap
                       order by prob desc, driver_number) as model_rank,
    row_number() over (partition by session_key, snapshot_lap
                       order by position_on_lap, driver_number) as baseline_rank
  from scored
)
select split, count(distinct session_key) as races,
  round(safe_divide(countif(model_rank <= 3 and is_podium),
                    countif(model_rank <= 3)), 3) as model_precision_at_3,
  round(safe_divide(countif(baseline_rank <= 3 and is_podium),
                    countif(baseline_rank <= 3)), 3) as baseline_precision_at_3
from ranked
group by split;
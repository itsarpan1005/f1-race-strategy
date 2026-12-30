create or replace model `chernobyl-animal-farm.gold.podium_model`
options (
  model_type = 'BOOSTED_TREE_CLASSIFIER',
  input_label_cols = ['is_podium'],
  data_split_method = 'CUSTOM',
  data_split_col = 'is_eval',
  max_iterations = 100,
  early_stop = true,
  learn_rate = 0.1,
  max_tree_depth = 4,
  subsample = 0.8,
  enable_global_explain = true
) as
with races as (
  select session_key,
         mod(row_number() over (order by session_key), 5) = 0 as is_eval
  from `chernobyl-animal-farm.gold.ml_podium_features`
  where not is_holdout_race
  group by session_key
)
select
  f.* except (session_key, driver_number, snapshot_lap, is_holdout_race),
  r.is_eval
from `chernobyl-animal-farm.gold.ml_podium_features` as f
join races as r using (session_key);



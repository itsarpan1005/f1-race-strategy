# Engineering notes • 2025 F1 telemetry

## 1. Where the data comes from

The project is `chernobyl-animal-farm` in `asia-south1`. Python 3.12 handles extraction and services. Cloud Run Jobs handle finite tasks. A Cloud Run service receives HTTP push deliveries. A paused 30-minute Cloud Scheduler job can trigger dbt. The pipeline is a historical batch plus replay with periodic transformations.

| Stage | What happens | Why it exists |
|---|---|---|
| Batch | Local OpenF1 extraction, GCS seed files, Cloud Run loader, BigQuery bronze | Repeatable history and reference data |
| Replay | Cloud Run producer publishes laps, pit and weather through Pub/Sub | Controlled retries and fault testing on a known race |
| Ingest | Strict Pydantic validation routes valid payloads to raw and type failures to GCS | Preserve original JSON and isolate contract failures |
| Silver | dbt parses JSON, checks keys and measures, deduplicates candidates, merges valid events and stores rejected rows | One usable record per business key, with reasons for rejects |
| Gold | dbt tables define the driver, lap, strategy and feature data | Compute definitions once and expose a consistent grain |
| BQML | SQL trains a boosted-tree classifier and evaluates ranked predictions | Compare ML to the simplest useful rule |
| Looker Studio | Three BigQuery queries feed the charts | Keep chart logic small and auditable |

**dbt in a sentence.** dbt compiles SQL templates and runs them in BigQuery. A model is a SQL transformation. `source()` names an external input. `ref()` names another model and gives dbt a dependency. `dbt build` executes selected resources and tests in dependency order. A pass count includes models and checks.

**Physical inputs from the reviewed SQL.** Bronze supplies laps, pit, weather, drivers, sessions, meetings, starting_grid and session_result. Raw contributes laps, pit and weather. A parsed model marked ephemeral becomes SQL inside its consumers. The dashboard queries gold directly. Page three uses silver weather via a gold view. Weather is context for viewers and is absent from the model inputs.

## 2. Warehouse design

**What is grain?** It is what a single row means. The dimension has one driver per race. Use both session_key and driver_number to join. Driver 27 appears in multiple races. A join on 27 alone would multiply rows across events. A race also has a different session key from qualifying. The grid model limits sessions to Qualifying, maps via meeting_key, and checks participation against race drivers, preventing sprint grids from duplicating rows.

**How does replay stay stable?** The lap parser combines bronze and raw with UNION ALL, preserving deliveries. SAFE parsing and casts turn bad inputs into values that can be checked. Invalid JSON, bad keys, type drift, negative durations and orphan drivers carry rejection reasons. Valid laps and pits use (session_key, driver_number, lap_number). Weather uses (session_key, date). On incremental runs, new keys and later arrivals qualify. ROW_NUMBER chooses one candidate by loaded_at descending and raw_hash descending. MERGE updates matching keys and inserts new ones.

**What does the fingerprint prove?** The tested replays preserved business values. Raw counts and arrival metadata may change. A later redelivery of old content could still overwrite a newer correction. A source version or event update time, with a deterministic tie-breaker, would address ordering more directly. Pub/Sub publish time helps with redelivery of the same message but cannot establish the business version of a republished stale event.

**How are positions reconstructed?** In gold.fct_laps, lap end equals start time plus duration. RANK orders end times for the same race and lap. The earliest crossing is the reference for gap to leader. LAG gives the preceding finish time for gap ahead. A running total of prior pit-in laps plus one numbers the stints. This is a same-lap crossing estimate. Cars can be lapped, and an official live classification may differ.

**What is clean pace?** A lap needs reliable session coverage, a duration, lap number above one, and neither a pit-in nor pit-out flag. The strategy mart takes the driver median. Safety-car and VSC periods can remain. Lap coverage is the sum of recorded laps divided by the sum of each driver’s maximum observed lap. The default threshold is 90%. It can miss a missing tail because the denominator is itself observed.

**What is crew performance?** Pit timing coverage is timed stops divided by all stops across a session, with an 80% default threshold. Seconds measures time stationary. Pit-lane duration also includes transit. Crew medians use all positive timed stops within the team and race. For stops of 2, 3 and 25 seconds the median is 3 and the mean is 10. Medians reduce outlier influence but a small sample can still be misleading.

## 3. Dashboard SQL

The three chart queries read from four logical views and the driver dimension. Views store SQL. An uncached replay query can run ML.PREDICT against refreshed features without retraining. Looker Studio may wrap each query with additional filters, grouping and sorting.

| Gold relation | Role |
|---|---|
| rpt_podium_replay · view | ML.PREDICT scores holdout rows. UNNEST extracts the true-class probability. The view flags both sets of picks. |
| dim_session_driver · table | Driver identity, race and reliable-lap flag |
| rpt_strategy · view | Formats stop laps as text and suppresses unreliable pace from mart_race_strategy. |
| rpt_pit_stops · view | Joins fct_laps to the strategy mart and keeps timed stops from reliable races. |
| fct_laps, mart_race_strategy | dbt tables at driver-lap and driver-race grain |
| ml_podium_features, podium_model | dbt feature table and separately trained BQML classifier |

### Silverstone

```sql
SELECT FORMAT('L%02d', p.snapshot_lap) AS Lap,
 ROUND(100 * MAX(IF(p.driver_number = 27, p.podium_probability, NULL)), 1) AS Hulkenberg,
 ROUND(100 * MAX(IF(p.driver_number = 44, p.podium_probability, NULL)), 1) AS Hamilton,
 COUNTIF(p.is_model_top3 AND p.is_podium) AS Model,
 COUNTIF(p.is_baseline_top3 AND p.is_podium) AS Baseline
FROM `chernobyl-animal-farm.gold.rpt_podium_replay` AS p
JOIN `chernobyl-animal-farm.gold.dim_session_driver` AS d USING (session_key, driver_number)
WHERE p.session_key = 9947 AND d.has_reliable_lap_data
GROUP BY p.snapshot_lap
```

**Read it from FROM upward.** Join checkpoint rows to a unique driver-race record. Keep only reliable Silverstone rows. GROUP BY collapses a field of drivers into one row per lap checkpoint. IF picks out each of two drivers. MAX extracts the one non-null probability for that driver in the group. A missing driver stays null. The two COUNTIFs count correct picks across the entire field. Zero-padding L05 through L50 keeps these laps in order when sorted as text.

### Race Explorer

```sql
WITH strategy AS (
 SELECT * FROM `chernobyl-animal-farm.gold.rpt_strategy` WHERE year = 2025
), crews AS (
 SELECT DISTINCT s.session_key, s.team_name,
  PERCENTILE_CONT(CAST(p.pit_stop_duration AS FLOAT64), 0.5)
  OVER (PARTITION BY s.session_key, s.team_name) AS median_s
 FROM `chernobyl-animal-farm.gold.rpt_pit_stops` AS p
 JOIN strategy AS s USING (session_key, driver_number)
 WHERE s.has_reliable_pit_timing AND p.pit_stop_duration > 0
)
SELECT IF(s.session_key = 9947, 'British Grand Prix', s.meeting_name) AS Race,
 s.name_acronym AS Driver, s.team_name AS Team,
 s.grid_position AS Grid, s.finish_position AS Finish,
 s.positions_gained AS Gain, s.n_stops AS Stops,
 ROUND(IF(s.has_reliable_lap_data, s.median_clean_lap_s, NULL), 2) AS Pace,
 ROUND(IF(s.has_reliable_pit_timing, c.median_s, NULL), 3) AS Seconds,
 s.strategy_label AS Strategy, s.result_status AS Status
FROM strategy AS s
LEFT JOIN crews AS c USING (session_key, team_name)
```

**Why aggregate before joining back?** A driver with three stops would appear three times if we displayed a raw driver-to-pit join. PERCENTILE_CONT calculates the 50th percentile for the team in that race. For an even count it interpolates the middle pair. DISTINCT leaves one row per race and team. LEFT JOIN retains drivers whose team has no valid timing. The single-race crew chart uses MAX to display one copy of a team’s repeated median. The Seconds > 0 filter belongs to this chart alone. A global filter would remove otherwise valid strategy rows.

**How was it built?** The report uses three 1,200 × 900 canvases. An original vector car illustration, headings, annotations and comparison panel were rendered into high-resolution background images. Native line and grouped-column charts sit on page one. Page two has a native race selector, sortable driver table and horizontal bars. Page three filters the gap chart and timing sheet by driver. The season count, stop annotations and comparison panel are fixed to this evaluation and need updating when inputs change.

### Lap telemetry

[The telemetry view](../sql/rpt_silverstone_telemetry.sql) keeps reliable Silverstone laps. It joins the dimension and strategy mart by race and driver. The score joins on lap as well. A left join preserves unscored laps. The other left join finds weather readings in the five minutes ending at lap completion. QUALIFY keeps the latest candidate for each driver-lap and retains a null if no observation matches. This avoids using future weather or counting a lap more than once.

[The chart query](../sql/09_telemetry.sql) formats the lap as L01 to L52 and maps column names for the report. Pace here means individual lap duration, including in- and out-laps. The explorer shows a median across clean laps. Trap is speed in km/h. Track is surface temperature in °C. Dry means zero reported rainfall. Air and StopTime remain available in the query for analysis. The driver filter keeps the line at one observation per lap.

## 4. Model evaluation

**What does the tree learn?** The binary label is whether the driver finishes in the top three. Boosting fits a sequence of trees that correct errors from earlier trees. The feature SQL selects every fifth lap with a usable position and reliable timing. Inputs include progress, position, gaps, stops so far, stint lap, pit-in flag, grid and team. The training SELECT removes session ID, driver number, checkpoint lap and holdout flag. is_podium is the target, and is_eval controls the split.

**Why split by race?** Consecutive checkpoints from the same driver are correlated and have the same final label. Random row splitting would mix near-duplicate race situations across partitions. Of 24 races, Silverstone is held out and Miami lacks reliable laps. The remaining 22 races give 4,812 rows. In session-key order, every fifth race goes to validation, yielding four validation and 18 fitting races. Silverstone adds 157 rows. This is a grouped split. It does not simulate training only on earlier calendar dates.

**How does evaluation work?** The existing train_podium_model.sql creates or replaces gold.podium_model with a custom split, up to 100 iterations, early stopping, learning rate 0.1, depth 4 and subsampling 0.8. evaluate_podium_model.sql uses ML.PREDICT, unnests the probability for the positive class and assigns two ROW_NUMBER rankings per race and checkpoint. The first sorts by descending probability and the second by ascending running position. Both break ties by driver number. The metric pools hits over selected picks, giving longer races with more checkpoints more weight.

| Silverstone checkpoints | Number | Model correct | Baseline correct |
|---|---:|---:|---:|
| L05 through L30 | 6 | 6 × 2 = 12 | 6 × 2 = 12 |
| L35 and L40 | 2 | 2 × 2 = 4 | 2 × 3 = 6 |
| L45 and L50 | 2 | 2 × 3 = 6 | 2 × 3 = 6 |
| All ten | 10 | 22 / 30 = 73.3% | 24 / 30 = 80.0% |

**Why 30 instead of 157?** The 157 rows are candidate driver snapshots. Each checkpoint selects just three. Matching hit counts do not imply identical driver selections. The two drivers on the line chart are narrative examples. A probability is a score, and the ranking determines the picks. A driver can rank third even below 50%.

**Did ML add value?** On four validation races the model scored 83.3% versus 79.2%, a 4.1 percentage-point advantage using the displayed rounded values. On Silverstone it trailed by 6.7 points. One race and ten correlated observations are too little to claim a general win. Keep the benchmark, evaluate more unseen races and compare by early, middle and late race.

**Could this run live?** The current feature divides lap number by the maximum observed lap from the finished race. That can reveal information unavailable at prediction time. Coverage flags also use whole-race aggregates. For live use, substitute scheduled laps known at the start, timestamp each feature as of a common cutoff, handle late events, validate chronologically, and reevaluate on fresh races. Keep Silverstone out of tuning.

## 5. Evidence and scope

| Check | Observed result |
|---|---|
| Repeat replay and two injected runs | Business-data fingerprint stable in silver according to the project test record |
| Semantic errors | Lap quarantine 10 negative + 10 orphan. Pit quarantine 4 negative + 4 orphan |
| Strict ingest | 10 lap + 4 pit type violations routed to GCS |
| Raw delivery counts after the documented tests | 3,368 lap, 152 pit and 620 weather records |
| Cloud Run deployment | f1-dbt-runner-hlsvq passed all 81 dbt steps with zero warnings, errors or skips. The earlier December 23 run passed 78. |
| Report walkthrough | 24 race choices. Silverstone HUL 19→3, HAM 5→4. Red Bull Racing 2.15 s and Kick Sauber 4.15 s team medians. Australia and Canada hide crew timings. Miami blanks pace. |

**Next steps.** Prioritize event ordering and features available at prediction time. Add typed race-control periods for green-flag pace. Keep the scheduler paused when the dataset is frozen. A dbt build refreshes the reviewed warehouse models. Retraining requires a separate SQL operation. No orchestrator or additional streaming service is needed to demonstrate the current workload.

## 6. Reporting checks

**Why can two versions of a top-three rule differ?** The view uses position_on_lap <= 3. The evaluator sorts by position and driver number and takes the first three. If positions are 1, 2, 3, 3, the view can select four drivers. For more than one holdout race, the view’s model ranking should also partition by session_key. Run the [parity check](../sql/08_ranking_parity.sql) after changing the inputs.

**What changed in deployment?** The [execution log](build-evidence.md) shows the feature table and two passing tests. The build checks the feature grain and requires the podium label to be present. Training the model is a separate operation.

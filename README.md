# F1 Race Strategy & Telemetry

**When did a P19 starter begin to look like a podium finisher?** At the 2025 British Grand Prix, Nico Hülkenberg climbed 16 places. At lap 25 a boosted tree gave him a 35% podium probability, against Lewis Hamilton’s 4.3%. Yet simply picking the running top three made two more correct picks across the race.

[Download the three-page PDF](docs/F1-Race-Strategy.pdf) · [Open interactive dashboard](https://datastudio.google.com/reporting/44403764-d35f-458c-b08c-5f4eb10131f4/page/jzCGG) · [Dashboard SQL](sql) · [Engineering notes](docs/engineering.md)

![Silverstone replay, podium probability and correct top-three picks by lap](docs/report-1.png)

## Walk through the race

| Open a page | Try this | BigQuery source |
|---|---|---|
| [Silverstone replay](https://datastudio.google.com/reporting/44403764-d35f-458c-b08c-5f4eb10131f4/page/jzCGG) | Compare laps 35 and 40 with lap 45. Hülkenberg was already third, but the model kept picking Verstappen until lap 45. | [Checkpoint query](sql/02_silverstone.sql) |
| [Race explorer](https://datastudio.google.com/reporting/44403764-d35f-458c-b08c-5f4eb10131f4/page/p_j6iit5eqae) | Compare grid, finish and pace across the 24 Grands Prix. Choose Canada to see the timing guardrail in action. | [Strategy and crews](sql/03_explorer.sql) |
| [Lap telemetry](https://datastudio.google.com/reporting/44403764-d35f-458c-b08c-5f4eb10131f4/page/p_er5rspjrae) | Follow HUL over 52 laps. Inspect gaps around his stops on laps 9 and 42, then switch drivers. | [Lap query](sql/09_telemetry.sql) |

## How the data moves

The platform combines a historical batch with a replay of Silverstone (session 9947). Replaying a known race makes failures and duplicate deliveries reproducible. The stream covers lap, pit and weather events. The dashboard is an interactive historical replay. The scheduler is paused. A live deployment would need time-safe features, incremental scoring and a measured refresh interval.

```mermaid
flowchart TD
  A["OpenF1 • Python 3.12"] --> B["GCS seed files"]
  B --> C["Cloud Run batch loader"]
  C --> D["BigQuery bronze"]
  B --> E["Cloud Run replay producer"] --> F["Pub/Sub push"]
  F --> G["Cloud Run ingest • Pydantic"]
  G --> H["BigQuery raw JSON"]
  G --> I["GCS dead letters"]
  D --> J["dbt on Cloud Run"]
  H --> J
  K["Cloud Scheduler • paused"] -.-> J
  J --> L["Silver tables"]
  J --> M["Quarantine tables"]
  L --> N["Gold dimensions, facts and marts"]
  N --> O["Podium features"]
  O --> P["BigQuery ML"]
  P --> Q["Gold reporting layer"]
  N --> Q
  L -->|Weather at lap end| Q
  Q --> R["Looker Studio"]
```

## From events to decisions

| Relation | What one row represents | Decision |
|---|---|---|
| [dim_session_driver](dbt/models/gold/dim_session_driver.sql) | One driver in a race | Join grid, results and team in the right race |
| [fct_laps](dbt/models/gold/fct_laps.sql) | One completed or recorded lap for a driver | Reconstruct position, gaps, pit flags and stints |
| [mart_race_strategy](dbt/models/gold/mart_race_strategy.sql) | One driver in a race | Compare grid to finish, strategy and median clean pace |
| [ml_podium_features](dbt/models/gold/ml_podium_features.sql) | One eligible driver at a five-lap checkpoint | Rank likely podium finishers |

## Reliability evidence

- **Repeat delivery.** Replaying the same race twice preserved the silver business-data fingerprint. The raw layer retains deliveries. Incremental dbt models merge on business keys.
- **Bad data.** Two fault-injection runs left the clean silver fingerprint unchanged. Quarantine caught 10 negative durations and 10 unknown drivers in laps, plus 4 of each in pit events. Strict ingest sent 10 lap and 4 pit type violations to GCS.
- **Deployment.** Cloud Run execution `f1-dbt-runner-hlsvq` passed **81 of 81 dbt steps** with zero errors, warnings or skips. The feature table and its grain and label tests account for three passes beyond the earlier build. [Execution evidence](docs/build-evidence.md)
- **Availability.** Race Explorer keeps the grid and result visible when just one timing metric fails its coverage check. The crew chart excludes Australia and Canada. Miami omits lap pace. Safety car and VSC laps can remain in the pace sample.

## Does the model beat the running order?

Each checkpoint contributes three picks. Precision@3 is the fraction of picks who eventually finish in the top three, pooled across the checkpoints in each split.

| Split | Races | Boosted trees | Current top three | Difference¹ |
|---|---:|---:|---:|---:|
| Validation | 4 | 83.3% | 79.2% | +4.1 pp |
| Silverstone holdout | 1 | 73.3% | 80.0% | −6.7 pp |

¹ Percentage-point differences use the displayed scores. The 4,812 eligible non-holdout rows span 18 fitting and 4 validation races. Silverstone contributes another 157 rows. Miami fails lap coverage. The ten Silverstone checkpoints share one outcome, so the result gives little evidence of general superiority. The model is a retrospective replay. It uses the final observed race length for progress.

[Training SQL](sql/train_podium_model.sql) · [Evaluation SQL](sql/evaluate_podium_model.sql) · [Check the 22 vs 24 picks](sql/04_reconcile.sql)

## Reporting views

Each view is a saved query in BigQuery. Looker Studio reads the results through three [custom queries](sql).

| View | How the report uses it |
|---|---|
| [rpt_podium_replay](sql/rpt_podium_replay.sql) | Runs ML.PREDICT on holdout features, extracts the positive-class probability and flags the two sets of podium picks |
| [rpt_strategy](sql/rpt_strategy.sql) | Formats stop laps as ordered text and masks pace when session coverage fails |
| [rpt_pit_stops](sql/rpt_pit_stops.sql) | Selects timed pit events from the lap fact for races with reliable pit timing. The chart query computes the median per race and team |
| [rpt_silverstone_telemetry](sql/rpt_silverstone_telemetry.sql) | Matches each driver-lap to the latest weather reading in the preceding five minutes and that lap’s prediction, if available |

## Explore the 24 races

![Race Explorer with driver gains and pit crew medians in seconds](docs/report-2.png)

Hülkenberg and Hamilton both stopped twice. Hamilton had a 0.11-second quicker median clean lap, yet finished one place behind. Pace, track position and the timing of stops answer different questions. These comparisons are descriptive.

## Follow one driver

![Silverstone telemetry with 52 laps, weather, pit markers and timing data](docs/report-3.png)

Each point measures seconds behind the first driver to complete that lap. The timing sheet shows individual laps, including pit laps. The podium column stays empty between checkpoints. Weather describes observed rainfall, not surface grip.

## Reproduce the report

With the source data loaded and the existing project profile configured, use Cloud Shell in `asia-south1`.

```bash
cd ~/f1-analytics/dbt
source ~/venvs/dbt/bin/activate
dbt build --profiles-dir .
```

A successful build creates or updates the silver and gold relations and runs their tests. The BQML training SQL is a separate model replacement operation. For an empty reporting layer, create the [four views](sql), with rpt_podium_replay before rpt_silverstone_telemetry, after building the gold tables and training the model. Use the evaluation SQL to inspect an existing model. [Report setup](docs/report-setup.md) covers the BigQuery inputs, quality checks, static annotations and refresh order. [Runner checks](docs/check-runner.sh) read execution metadata and logs without starting a job.

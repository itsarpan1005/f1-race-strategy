# Rebuilding the Looker Studio report

[Silverstone](https://datastudio.google.com/reporting/44403764-d35f-458c-b08c-5f4eb10131f4/page/jzCGG) · [Race Explorer](https://datastudio.google.com/reporting/44403764-d35f-458c-b08c-5f4eb10131f4/page/p_j6iit5eqae) · [Lap telemetry](https://datastudio.google.com/reporting/44403764-d35f-458c-b08c-5f4eb10131f4/page/p_er5rspjrae) · [Offline PDF](F1-Race-Strategy.pdf)

## Data setup

Use the BigQuery connector and GoogleSQL with project `chernobyl-animal-farm`, location `asia-south1`. The three custom SELECTs below are the chart sources. The four `rpt_*` objects are logical views. Their [CREATE VIEW definitions](../sql) include the three definitions exported from gold.INFORMATION_SCHEMA.TABLES and the added telemetry query. Use these only when creating missing views in a new environment. The deployed views already exist. Create rpt_podium_replay before rpt_silverstone_telemetry in a new environment.

1. Check the reporting objects with [00_inventory.sql](../sql/00_inventory.sql). Run [01_baseline.sql](../sql/01_baseline.sql) to check the dbt inputs. Expect one holdout (9947), unreliable laps at 10033 and unreliable pit timing at 9693 and 9963.
2. Create one BigQuery **Custom Query** source per page. Paste [02_silverstone.sql](../sql/02_silverstone.sql), [03_explorer.sql](../sql/03_explorer.sql) and [09_telemetry.sql](../sql/09_telemetry.sql) separately. Keep the race control local to page 2.
3. Run [04_reconcile.sql](../sql/04_reconcile.sql) after a refresh. Expect 10 checkpoints, 157 driver rows, zero invalid scores or bad checkpoints, 22/30 and 24/30. [05_race_checks.sql](../sql/05_race_checks.sql) should return no issues for the frozen 2025 data.

## How refresh works

A dbt build updates the gold tables. Reading rpt_podium_replay invokes ML.PREDICT with the existing model on holdout features. The query unnests the positive-class probability and joins driver identity. There is no separate stored prediction table in this path. Looker Studio may reuse cached results. Changing the underlying features does not train the model. Inference can incur BigQuery usage when viewers refresh the report.

The deployed view ranks the model by checkpoint with a driver-number tie-breaker. This works for one holdout race. For multiple holdouts partition by session_key and snapshot_lap. The baseline uses position_on_lap <= 3. A tie at the cutoff can give more than three picks, while the evaluation script chooses exactly three by position and driver number. [Check both sets of flags](../sql/08_ranking_parity.sql) before reporting refreshed results. Expected values for this report are one race, 10 checkpoints, 157 rows, zero differing flags and 22 versus 24 hits.

## Canvas and charts

Use three 1,200 × 900 pages, fit to width and native page navigation. Add the appropriate 2,400 × 1,800 PNG as a full-page image behind the controls. The data marks, legend and axes are native components. Approximate placement in canvas pixels follows.

| Page and component | x, y, width, height | Setup |
|---|---|---|
| 1 · Line | 46, 386, 632, 238 | Lap ascending, Hulkenberg in lime, Hamilton in orange. Numbers already use 0–100 units. |
| 1 · Grouped columns | 726, 386, 428, 238 | Lap ascending, Baseline then Model. Both series use the same scale from zero through three. |
| 2 · Drop-down | 782, 140, 345, 67 | Race, single selection, disable select-all. Default British Grand Prix. |
| 2 · Table | 52, 342, 650, 350 | Driver, Grid, Finish, Gain, Stops, Pace. Sort by Gain descending. Scroll for remaining entrants. |
| 2 · Horizontal bars | 740, 342, 408, 350 | Team, MAX(Seconds) ascending. Apply Seconds > 0 only to this chart. |
| 3 · Drop-down | 782, 140, 345, 67 | Driver, single selection. Default HUL. |
| 3 · Line | 50, 315, 1100, 152 | Dimension Lap ascending, metric Gap in seconds. Allow at least 52 points. |
| 3 · Table | 52, 568, 1098, 236 | Lap ascending, Weather, Pit, Pos, Stint, Gap, Ahead, Pace, S1–S3, Trap, Track and Podium. Scroll to later laps. |

The drivers on each team share one team median in a race. MAX displays one copy. This relies on the single-race filter. Multi-race comparisons need a fresh median across the underlying stops. The chart compares stationary time. Full pit-lane time includes transit.

## Updating the artwork

The car illustration, headings, stop laps, 24-race count, coverage notes and bottom comparison on page 1 are fixed for this analysis. The comparison uses the recorded BQML evaluation. Recheck it against [evaluation SQL](../sql/evaluate_podium_model.sql) whenever data or the model changes. Edited SQL alone cannot update text printed on the artwork.

Use [telemetry1.png](telemetry1.png), [telemetry2.png](telemetry2.png) and [telemetry3.png](telemetry3.png) as supplied. To change them, edit [layout.js](layout.js) and run `bash docs/render.sh` from the repository root with Node.js, Inkscape, Inter, Barlow Condensed and DejaVu Sans Mono. Replace the report backgrounds, refresh chart data, verify the guardrails and export all three pages and check the lap order. The PDF captures only visible table rows and has no interactive controls.

Source for the printed lap 9 and 42 stop markers · [British Grand Prix pit stop summary](https://www.formula1.com/en/results/2025/races/1277/great-britain/pit-stop-summary).

## Independent cross-check

For an environment with the original dbt gold tables and trained model but no reporting layer, [06_direct_replay.sql](../sql/06_direct_replay.sql) scores Silverstone directly. [07_direct_explorer.sql](../sql/07_direct_explorer.sql) derives the crew median from timed pit-in records in the lap fact. Compare this to page 2 before substituting it. Both the deployed pit view and this check depend on a matching lap. Pit records without a lap can be absent from both. Both are optional read-only reference implementations. They have not been executed against this project. The report uses 02, 03 and 09.

# Cloud Run verification

| Execution | Evidence | What it establishes |
|---|---|---|
| `f1-dbt-runner-zjvcn` | Completed on 2026-12-23 at 13:06:39 UTC in 52.12 seconds. PASS=78, WARN=0, ERROR=0 | Earlier successful run |
| `f1-dbt-runner-hlsvq` | Completed successfully. PASS=81, WARN=0, ERROR=0, SKIP=0 | The deployed job built the podium feature table and ran its two checks |

The configured image tag was `f1-dbt:20261230-1430`. The following lines are from the later execution’s Cloud Logging output in chronological order. BigQuery reports table size and processed bytes here in rounded units.

```text
11:22:51  72 of 81 START sql table model gold.ml_podium_features ......................... [RUN]
11:22:52  72 of 81 OK created sql table model gold.ml_podium_features .................... [CREATE TABLE (5.0k rows, 1.6 MiB processed) in 1.19s]
11:22:52  73 of 81 START test assert_ml_podium_features_grain ............................ [RUN]
11:22:52  74 of 81 START test not_null_ml_podium_features_is_podium ...................... [RUN]
11:22:53  73 of 81 PASS assert_ml_podium_features_grain .................................. [PASS in 0.46s]
11:22:53  74 of 81 PASS not_null_ml_podium_features_is_podium ............................ [PASS in 0.64s]
11:22:54  Completed successfully
11:22:54  Done. PASS=81 WARN=0 ERROR=0 SKIP=0 NO-OP=0 REUSED=0 TOTAL=81
```

The three additional passes correspond to one model and two tests. The intended feature grain is one row per session, driver and checkpoint. The label test requires is_podium to be populated. The earlier feature inventory of 4,812 development rows plus 157 holdout rows totals 4,969, consistent with the rounded 5.0k log entry.

The build log demonstrates execution of the feature pipeline. The BQML training script is a separate operation. The run was started manually and the automated schedule remains paused. The exact image digest for this execution is available via `bash docs/check-runner.sh logs f1-dbt-runner-hlsvq`.

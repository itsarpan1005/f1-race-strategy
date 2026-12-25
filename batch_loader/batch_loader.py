#!/usr/bin/env python3
"""
Batch loader: GCS seed bucket (JSON Lines) -> BigQuery bronze.

One bronze table per OpenF1 endpoint, one row per source record:

    raw_json            STRING     the source line, untouched (typing happens in silver)
    source_file         STRING     gs:// URI of the file the row came from
    source_line         INT64      1-based line number inside that file
    source_session_key  INT64      session_key from the FILE NAME (NULL for sessions/meetings).
                                   NOTE: for starting_grid this is the race key, while the
                                   payload carries the qualifying key. Join on meeting_key +
                                   driver_number in silver.
    loaded_at           TIMESTAMP  one value per loader run

Rules:
  * drivers, stints, position, race_control, session_result, starting_grid: all races
  * laps, pit, weather: training races only (the replay race arrives via Pub/Sub)
  * sessions, meetings: once each
  * every table is replaced atomically (WRITE_TRUNCATE), so reruns are idempotent
"""
from __future__ import annotations

import argparse
import json
import logging
import os
import re
import sys
import tempfile
from datetime import datetime, timezone

from google.cloud import bigquery, storage

log = logging.getLogger("batch_loader")

KEY_RE = re.compile(r"session_key=(\d+)\.jsonl$")

ALL_RACE_ENDPOINTS = [
    "drivers", "stints", "position", "race_control", "session_result", "starting_grid",
]
TRAINING_ONLY_ENDPOINTS = ["laps", "pit", "weather"]
SEASON_ENDPOINTS = ["sessions", "meetings"]

SCHEMA = [
    bigquery.SchemaField("raw_json", "STRING", mode="REQUIRED"),
    bigquery.SchemaField("source_file", "STRING", mode="REQUIRED"),
    bigquery.SchemaField("source_line", "INT64", mode="REQUIRED"),
    bigquery.SchemaField("source_session_key", "INT64"),
    bigquery.SchemaField("loaded_at", "TIMESTAMP", mode="REQUIRED"),
]


# ----------------------------------------------------------------------------- planning
def list_race_files(bucket, prefix: str, endpoint: str) -> dict[int, "storage.Blob"]:
    """session_key -> blob for one per-race endpoint."""
    out = {}
    for blob in bucket.list_blobs(prefix=f"{prefix}/{endpoint}/"):
        m = KEY_RE.search(blob.name)
        if m:
            out[int(m.group(1))] = blob
    return out


def build_plan(bucket, prefix: str, season: int, replay_key: int, expected_races: int):
    """Returns {table: [(session_key | None, blob), ...]} after validating the seed."""
    files = {
        ep: list_race_files(bucket, prefix, ep)
        for ep in ALL_RACE_ENDPOINTS + TRAINING_ONLY_ENDPOINTS
    }
    race_keys = set(files["drivers"])

    # every per-race endpoint must cover exactly the same races
    for ep, f in files.items():
        if set(f) != race_keys:
            diff = sorted(set(f) ^ race_keys)
            raise SystemExit(f"Seed mismatch: '{ep}' differs from 'drivers' for session_keys {diff}")
    if len(race_keys) != expected_races:
        raise SystemExit(f"Expected {expected_races} races in the seed, found {len(race_keys)}")
    if replay_key not in race_keys:
        raise SystemExit(f"replay session_key {replay_key} is not one of the seeded races")

    plan: dict[str, list] = {}
    for ep in SEASON_ENDPOINTS:
        name = f"{prefix}/{ep}/year={season}.jsonl"
        blob = bucket.get_blob(name)
        if blob is None:
            raise SystemExit(f"Missing seed file gs://{bucket.name}/{name}")
        plan[ep] = [(None, blob)]
    for ep in ALL_RACE_ENDPOINTS:
        plan[ep] = [(k, files[ep][k]) for k in sorted(race_keys)]
    for ep in TRAINING_ONLY_ENDPOINTS:
        plan[ep] = [(k, files[ep][k]) for k in sorted(race_keys) if k != replay_key]
    return plan


# ----------------------------------------------------------------------------- loading
def iter_rows(blobs, loaded_at: str):
    for session_key, blob in blobs:
        uri = f"gs://{blob.bucket.name}/{blob.name}"
        with blob.open("r", encoding="utf-8") as fh:
            for line_no, line in enumerate(fh, start=1):
                line = line.rstrip("\r\n")
                if not line.strip():
                    continue
                if not isinstance(json.loads(line), dict):  # fail loudly on a corrupt row
                    raise ValueError(f"{uri}:{line_no} is not a JSON object")
                yield {
                    "raw_json": line,
                    "source_file": uri,
                    "source_line": line_no,
                    "source_session_key": session_key,
                    "loaded_at": loaded_at,
                }


def load_table(bq: bigquery.Client, table_id: str, blobs, loaded_at: str) -> int:
    """Spool rows to a temp file, then one WRITE_TRUNCATE load job (atomic per table)."""
    n = 0
    with tempfile.TemporaryFile() as tmp:
        for row in iter_rows(blobs, loaded_at):
            tmp.write((json.dumps(row, ensure_ascii=False) + "\n").encode("utf-8"))
            n += 1
        if n == 0:
            raise RuntimeError(f"{table_id}: no rows read, refusing to truncate the table")
        cfg = bigquery.LoadJobConfig(
            source_format=bigquery.SourceFormat.NEWLINE_DELIMITED_JSON,
            schema=SCHEMA,
            write_disposition=bigquery.WriteDisposition.WRITE_TRUNCATE,
            create_disposition=bigquery.CreateDisposition.CREATE_IF_NEEDED,
        )
        job = bq.load_table_from_file(tmp, table_id, job_config=cfg, rewind=True)
        job.result()
    if job.output_rows != n:
        raise RuntimeError(f"{table_id}: wrote {n} rows but BigQuery reports {job.output_rows}")
    return n


# ----------------------------------------------------------------------------- main
def parse_args():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--bucket", default=os.getenv("SEED_BUCKET", "f1-analytics-raw"))
    p.add_argument("--prefix", default=os.getenv("SEED_PREFIX", "openf1"))
    p.add_argument("--season", type=int, default=int(os.getenv("SEASON", "2025")))
    p.add_argument("--dataset", default=os.getenv("BRONZE_DATASET", "bronze"))
    p.add_argument("--location", default=os.getenv("BQ_LOCATION", "asia-south1"))
    p.add_argument("--expected-races", type=int, default=int(os.getenv("EXPECTED_RACES", "24")))
    p.add_argument("--replay-session-key", type=int,
                   default=int(os.environ["REPLAY_SESSION_KEY"]) if "REPLAY_SESSION_KEY" in os.environ else None,
                   help="race excluded from laps/pit/weather (env REPLAY_SESSION_KEY)")
    p.add_argument("--only", default=os.getenv("ONLY_TABLES", ""),
                   help="comma-separated subset of tables to (re)load")
    p.add_argument("--dry-run", action="store_true", help="validate the seed and print the plan; touch nothing in BigQuery")
    args = p.parse_args()
    if args.replay_session_key is None:
        p.error("replay session_key is required (--replay-session-key or env REPLAY_SESSION_KEY)")
    return args


def main() -> int:
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    args = parse_args()

    gcs = storage.Client()
    bucket = gcs.bucket(args.bucket)
    plan = build_plan(bucket, args.prefix, args.season, args.replay_session_key, args.expected_races)

    if args.only:
        wanted = {t.strip() for t in args.only.split(",") if t.strip()}
        unknown = wanted - set(plan)
        if unknown:
            raise SystemExit(f"Unknown tables in --only: {sorted(unknown)}")
        plan = {t: b for t, b in plan.items() if t in wanted}

    if args.dry_run:
        for table, blobs in plan.items():
            size = sum((b.size or 0) for _, b in blobs)
            log.info("DRY RUN %-15s %3d files %10.1f KB", table, len(blobs), size / 1024)
        log.info("replay race %s excluded from: %s", args.replay_session_key, ", ".join(TRAINING_ONLY_ENDPOINTS))
        return 0

    bq = bigquery.Client(location=args.location)
    ds = bq.get_dataset(f"{bq.project}.{args.dataset}")  # must be created up front (see runbook)
    if ds.location.lower() != args.location.lower():
        raise SystemExit(f"Dataset {ds.dataset_id} is in {ds.location}, expected {args.location}")

    loaded_at = datetime.now(timezone.utc).isoformat()
    summary = {}
    for table, blobs in plan.items():
        table_id = f"{bq.project}.{args.dataset}.{table}"
        n = load_table(bq, table_id, blobs, loaded_at)
        summary[table] = (len(blobs), n)
        log.info("loaded %-15s %3d files %9d rows -> %s", table, len(blobs), n, table_id)

    log.info("DONE %d tables, %d rows total", len(summary), sum(r for _, r in summary.values()))
    return 0


if __name__ == "__main__":
    sys.exit(main())
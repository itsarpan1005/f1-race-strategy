#!/usr/bin/env python3
"""
Extract one season of OpenF1 *Race* sessions and stage them in a GCS seed bucket.

Layout (identical in --cache-dir locally and under gs://<bucket>/<prefix>/):
    meetings/year=YYYY.jsonl
    sessions/year=YYYY.jsonl
    <endpoint>/session_key=NNNN.jsonl     one file per race per endpoint (raw rows, untouched)
    _manifest/extract_YYYY.json           row counts + replay-candidate stats per race

Design notes
- Every race gets the SAME 9 endpoints. Which race is the "replay" race is decided
  later (replay producer config / dbt split), not here.
- Cache first: a file that already exists locally is never re-requested, so a crash,
  a 429 storm or Ctrl-C just means "run it again".
- Rows are written exactly as the API returned them (JSON Lines). No cleaning here;
  fault injection happens later in the replay producer.

Usage
    pip install requests google-cloud-storage
    gcloud auth application-default login

    python extract_openf1.py --year 2025 --list-races
    python extract_openf1.py --year 2025 --limit 1 --no-upload          # smoke test, ~11 requests
    python extract_openf1.py --year 2025 --bucket my-f1-seed            # full season, ~8 min
"""
from __future__ import annotations

import argparse
import json
import logging
import sys
import time
from collections import deque
from datetime import datetime, timezone
from pathlib import Path

import requests

log = logging.getLogger("extract_openf1")

BASE_URL = "https://api.openf1.org/v1"

# (endpoint, field used to filter). starting_grid is queried by meeting_key because
# OpenF1 may key the grid to the qualifying session instead of the race session;
# the rows are still stored under the race's session_key file name.
RACE_ENDPOINTS: list[tuple[str, str]] = [
    ("drivers", "session_key"),
    ("laps", "session_key"),
    ("pit", "session_key"),
    ("stints", "session_key"),
    ("position", "session_key"),
    ("race_control", "session_key"),
    ("weather", "session_key"),
    ("session_result", "session_key"),
    ("starting_grid", "meeting_key"),
]


# --------------------------------------------------------------------------- #
# HTTP: rate limiting + retries
# --------------------------------------------------------------------------- #
class RateLimiter:
    """Sliding window: <= per_min calls in any 60 s and >= min_gap seconds between calls.

    Defaults sit just under the documented 30/min and 3/s limits.
    """

    def __init__(self, per_min: int = 28, min_gap: float = 0.4) -> None:
        self.per_min = per_min
        self.min_gap = min_gap
        self.calls: deque[float] = deque()

    def wait(self) -> None:
        while True:
            now = time.monotonic()
            while self.calls and now - self.calls[0] >= 60:
                self.calls.popleft()
            gap_wait = (self.calls[-1] + self.min_gap - now) if self.calls else 0.0
            window_wait = (self.calls[0] + 60 - now) if len(self.calls) >= self.per_min else 0.0
            delay = max(gap_wait, window_wait)
            if delay <= 0:
                break
            time.sleep(delay)
        self.calls.append(time.monotonic())


class OpenF1Client:
    def __init__(self, limiter: RateLimiter, max_retries: int = 6) -> None:
        self.limiter = limiter
        self.max_retries = max_retries
        self.http = requests.Session()
        self.http.headers["User-Agent"] = "f1-portfolio-extract/0.1"

    def get(self, endpoint: str, params: dict) -> list[dict]:
        url = f"{BASE_URL}/{endpoint}"
        for attempt in range(1, self.max_retries + 1):
            self.limiter.wait()
            try:
                resp = self.http.get(url, params=params, timeout=60)
            except requests.RequestException as exc:
                self._sleep(attempt, f"network error ({exc})")
                continue

            if resp.status_code == 200:
                data = resp.json()
                if not isinstance(data, list):
                    raise RuntimeError(f"Unexpected payload from {endpoint} {params}: {str(data)[:200]}")
                return data
            if resp.status_code == 404:  # OpenF1 answers 404 "No results found" for empty sets
                log.warning("No results: %s %s", endpoint, params)
                return []
            if resp.status_code == 429 or resp.status_code >= 500:
                retry_after = resp.headers.get("Retry-After", "")
                override = float(retry_after) if retry_after.replace(".", "", 1).isdigit() else None
                if resp.status_code == 429 and override is None:
                    override = 30.0
                self._sleep(attempt, f"HTTP {resp.status_code}", override)
                continue
            resp.raise_for_status()  # other 4xx: our bug, do not retry
        raise RuntimeError(f"Giving up on {endpoint} {params} after {self.max_retries} attempts")

    @staticmethod
    def _sleep(attempt: int, reason: str, override: float | None = None) -> None:
        delay = override if override is not None else min(2 ** attempt, 60)
        log.warning("%s - retrying in %.0fs (attempt %d)", reason, delay, attempt)
        time.sleep(delay)


# --------------------------------------------------------------------------- #
# Local cache (JSON Lines)
# --------------------------------------------------------------------------- #
def write_jsonl(path: Path, rows: list[dict]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    with tmp.open("w", encoding="utf-8") as f:
        for row in rows:
            f.write(json.dumps(row, ensure_ascii=False, separators=(",", ":")) + "\n")
    tmp.replace(path)  # atomic: a half-written file is never mistaken for a cache hit


def read_jsonl(path: Path) -> list[dict]:
    with path.open(encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def fetch_cached(
    client: OpenF1Client, cache_dir: Path, rel_path: str, endpoint: str, params: dict,
    refetch_empty: bool = False,
) -> list[dict]:
    path = cache_dir / rel_path
    if path.exists() and not (refetch_empty and path.stat().st_size == 0):
        return read_jsonl(path)
    rows = client.get(endpoint, params)
    write_jsonl(path, rows)
    log.info("fetched %-16s %-28s %6d rows", endpoint, rel_path.split("/")[-1], len(rows))
    return rows


# --------------------------------------------------------------------------- #
# Per-race sanity stats (also help you pick the replay race)
# --------------------------------------------------------------------------- #
def race_stats(data: dict[str, list[dict]]) -> dict:
    laps, pit, weather = data["laps"], data["pit"], data["weather"]
    sc_msgs = [
        str(r.get("message") or "").upper()
        for r in data["race_control"] if r.get("category") == "SafetyCar"
    ]
    return {
        "rows": {k: len(v) for k, v in data.items()},
        "drivers_in_laps": len({r.get("driver_number") for r in laps}),
        "laps_null_duration": sum(1 for r in laps if r.get("lap_duration") is None),
        "laps_null_date_start": sum(1 for r in laps if r.get("date_start") is None),
        "pit_with_stop_duration": sum(1 for r in pit if r.get("stop_duration") is not None),
        "pit_with_lane_duration": sum(1 for r in pit if r.get("lane_duration") is not None),
        "weather_rain_rows": sum(1 for r in weather if r.get("rainfall")),
        "safety_car_deployments": sum(1 for m in sc_msgs if m.startswith("SAFETY CAR DEPLOYED")),
        "vsc_deployments": sum(1 for m in sc_msgs if m.startswith("VIRTUAL SAFETY CAR DEPLOYED")),
        "result_rows_with_position": sum(1 for r in data["session_result"] if r.get("position") is not None),
        "grid_session_keys": sorted({r.get("session_key") for r in data["starting_grid"]}),
    }


def find_problems(stats: dict) -> list[str]:
    problems = [f"no {ep} rows" for ep, n in stats["rows"].items() if n == 0]
    if stats["result_rows_with_position"] < 3:
        problems.append("<3 classified results (podium label unusable)")
    if stats["rows"]["pit"] and not stats["pit_with_stop_duration"]:
        problems.append("pit rows but no stop_duration")
    return problems


def print_summary(entries: list[dict]) -> None:
    print(f"\n{'session_key':>11} {'country':<14} {'laps':>5} {'pit':>4} {'stopdur':>7} "
          f"{'rain':>5} {'SC':>3} {'VSC':>3}  problems")
    for e in entries:
        print(f"{e['session_key']:>11} {str(e['country_name'])[:14]:<14} {e['rows']['laps']:>5} "
              f"{e['rows']['pit']:>4} {e['pit_with_stop_duration']:>7} {e['weather_rain_rows']:>5} "
              f"{e['safety_car_deployments']:>3} {e['vsc_deployments']:>3}  {'; '.join(e['problems'])}")


def print_races(races: list[dict]) -> None:
    print(f"{'#':>2}  {'session_key':>11}  {'meeting_key':>11}  {'date':<10}  country / circuit")
    for i, r in enumerate(races, 1):
        print(f"{i:>2}  {r['session_key']:>11}  {r['meeting_key']:>11}  {r['date_start'][:10]:<10}  "
              f"{r.get('country_name')} / {r.get('circuit_short_name')}")


# --------------------------------------------------------------------------- #
# GCS upload
# --------------------------------------------------------------------------- #
def upload_dir(cache_dir: Path, bucket_name: str, prefix: str, force: bool) -> None:
    from google.cloud import storage  # imported lazily so --no-upload needs no GCP libs

    bucket = storage.Client().bucket(bucket_name)
    uploaded = skipped = 0
    for path in sorted(cache_dir.rglob("*")):
        if not path.is_file() or path.suffix == ".tmp":
            continue
        rel = path.relative_to(cache_dir).as_posix()
        blob = bucket.blob(f"{prefix}/{rel}")
        # manifests are always overwritten; data files only if missing (they are immutable)
        if not force and not rel.startswith("_manifest/") and blob.exists():
            skipped += 1
            continue
        ctype = "application/x-ndjson" if path.suffix == ".jsonl" else "application/json"
        blob.upload_from_filename(str(path), content_type=ctype)
        uploaded += 1
    log.info("GCS upload done: %d uploaded, %d already present -> gs://%s/%s/",
             uploaded, skipped, bucket_name, prefix)


# --------------------------------------------------------------------------- #
# Main
# --------------------------------------------------------------------------- #
def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--year", type=int, default=2025)
    p.add_argument("--bucket", help="GCS seed bucket name (no gs:// prefix)")
    p.add_argument("--prefix", default="openf1", help="object prefix inside the bucket")
    p.add_argument("--cache-dir", default="./cache/openf1")
    p.add_argument("--list-races", action="store_true", help="print the season's race sessions and exit")
    p.add_argument("--session-key", type=int, nargs="+", help="only extract these race session_keys")
    p.add_argument("--limit", type=int, help="only extract the first N races (smoke test)")
    p.add_argument("--no-upload", action="store_true", help="extract to the local cache only")
    p.add_argument("--force-upload", action="store_true", help="re-upload files that already exist in GCS")
    p.add_argument("--refetch-empty", action="store_true", help="re-request cached files that are empty")
    args = p.parse_args(argv)
    if not (args.no_upload or args.list_races or args.bucket):
        p.error("--bucket is required unless --no-upload or --list-races is given")
    return args


def main(argv: list[str] | None = None, client: OpenF1Client | None = None) -> int:
    args = parse_args(argv)
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)-7s %(message)s")
    cache_dir = Path(args.cache_dir)
    client = client or OpenF1Client(RateLimiter())

    sessions = fetch_cached(client, cache_dir, f"sessions/year={args.year}.jsonl",
                            "sessions", {"year": args.year}, args.refetch_empty)
    now = datetime.now(timezone.utc)

    def finished(s: dict) -> bool:
        end = datetime.fromisoformat(s["date_end"].replace("Z", "+00:00"))
        return (end if end.tzinfo else end.replace(tzinfo=timezone.utc)) < now

    races = sorted(
        (s for s in sessions
         if s.get("session_name") == "Race" and not s.get("is_cancelled") and finished(s)),
        key=lambda s: s["date_start"],
    )
    if args.list_races:
        print_races(races)
        return 0

    partial = bool(args.session_key or args.limit)
    if args.session_key:
        races = [r for r in races if r["session_key"] in set(args.session_key)]
    if args.limit:
        races = races[: args.limit]
    if not races:
        log.error("No race sessions selected")
        return 1

    fetch_cached(client, cache_dir, f"meetings/year={args.year}.jsonl",
                 "meetings", {"year": args.year}, args.refetch_empty)

    log.info("Extracting %d races x %d endpoints (<= %d requests, cache hits are free)",
             len(races), len(RACE_ENDPOINTS), len(races) * len(RACE_ENDPOINTS))

    entries: list[dict] = []
    for i, race in enumerate(races, 1):
        sk, mk = race["session_key"], race["meeting_key"]
        log.info("[%d/%d] %s (session_key=%s)", i, len(races), race.get("country_name"), sk)
        data: dict[str, list[dict]] = {}
        for endpoint, field in RACE_ENDPOINTS:
            value = sk if field == "session_key" else mk
            data[endpoint] = fetch_cached(
                client, cache_dir, f"{endpoint}/session_key={sk}.jsonl",
                endpoint, {field: value}, args.refetch_empty,
            )
        stats = race_stats(data)
        entries.append({
            "session_key": sk,
            "meeting_key": mk,
            "country_name": race.get("country_name"),
            "circuit_short_name": race.get("circuit_short_name"),
            "date_start": race.get("date_start"),
            **stats,
            "problems": find_problems(stats),
        })

    manifest = {
        "year": args.year,
        "extracted_at": datetime.now(timezone.utc).isoformat(),
        "partial": partial,
        "races": entries,
    }
    name = f"extract_{args.year}{'_partial' if partial else ''}.json"
    manifest_path = cache_dir / "_manifest" / name
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")

    print_summary(entries)

    if not args.no_upload:
        upload_dir(cache_dir, args.bucket, args.prefix.strip("/"), args.force_upload)
    return 0


if __name__ == "__main__":
    sys.exit(main())
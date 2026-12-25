import argparse
import json
import os
import random
import time
from datetime import datetime, timedelta

from google.cloud import pubsub_v1, storage

TOPIC_FOR = {"laps": "f1-laps", "pit": "f1-pit", "weather": "f1-weather"}


def _parse_dt(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00"))


def lap_event_time(record):
    date_start = record.get("date_start")
    if date_start is None:
        return None  # not expected for 9947 (0 nulls found), guarded anyway
    dt = _parse_dt(date_start)
    duration = record.get("lap_duration")
    if duration is not None:
        dt = dt + timedelta(seconds=float(duration))
    return dt


def simple_event_time(record):
    date = record.get("date")
    return _parse_dt(date) if date is not None else None


EVENT_TIME_FOR = {"laps": lap_event_time, "pit": simple_event_time, "weather": simple_event_time}


def parse_args():
    p = argparse.ArgumentParser()
    p.add_argument("--replay-session-key", type=int,
                   default=int(os.environ.get("REPLAY_SESSION_KEY", "9947")))
    p.add_argument("--seed-bucket",
                   default=os.environ.get("SEED_BUCKET", "f1-analytics-raw"))
    p.add_argument("--min-delay-seconds", type=float,
                   default=float(os.environ.get("MIN_DELAY_SECONDS", "1.0")))
    p.add_argument("--max-delay-seconds", type=float,
                   default=float(os.environ.get("MAX_DELAY_SECONDS", "2.0")))
    p.add_argument("--dry-run", action="store_true",
                   default=os.environ.get("DRY_RUN", "false").lower() == "true")
    return p.parse_args()


def load_events(gcs_client, bucket_name, session_key, endpoint):
    blob = gcs_client.bucket(bucket_name).blob(
        f"openf1/{endpoint}/session_key={session_key}.jsonl"
    )
    text = blob.download_as_text()
    time_fn = EVENT_TIME_FOR[endpoint]
    events = []
    for i, line in enumerate(text.splitlines()):
        line = line.strip()
        if not line:
            continue
        record = json.loads(line)
        event_time = time_fn(record)
        if event_time is None:
            raise ValueError(f"{endpoint} line {i}: no usable timestamp -- {line[:150]}")
        events.append({
            "topic": endpoint,
            "raw_bytes": line.encode("utf-8"),
            "event_time": event_time,
            "orig_index": i,
        })
    return events


def maybe_corrupt(topic, raw_bytes):
    # Fault-injection hook (duplicates, null lap_duration, out-of-order,
    # late corrections, negative durations, type drift, orphan
    # driver_number, extra fields). No-op for now.
    return raw_bytes


def main():
    args = parse_args()
    project_id = os.environ["PROJECT_ID"]
    gcs_client = storage.Client(project=project_id)

    all_events = []
    for endpoint in ("laps", "pit", "weather"):
        events = load_events(gcs_client, args.seed_bucket, args.replay_session_key, endpoint)
        print(f"loaded {len(events)} {endpoint} events", flush=True)
        all_events.extend(events)

    # Deterministic tie-break so the same replay always produces the same
    # publish order -- needed for "replay twice -> identical silver".
    all_events.sort(key=lambda e: (e["event_time"], e["topic"], e["orig_index"]))

    print(f"merged timeline: {len(all_events)} events, "
          f"{all_events[0]['event_time']} to {all_events[-1]['event_time']}", flush=True)

    counts = {"laps": 0, "pit": 0, "weather": 0}

    if args.dry_run:
        print("DRY RUN -- first 5 and last 5 events:", flush=True)
        for e in all_events[:5] + all_events[-5:]:
            print(f"  {e['event_time']}  {e['topic']}", flush=True)
        for e in all_events:
            counts[e["topic"]] += 1
        print(f"would publish: {counts}", flush=True)
        return

    publisher = pubsub_v1.PublisherClient()
    topic_paths = {ep: publisher.topic_path(project_id, name) for ep, name in TOPIC_FOR.items()}

    start = time.monotonic()
    for i, e in enumerate(all_events):
        payload = maybe_corrupt(e["topic"], e["raw_bytes"])
        future = publisher.publish(topic_paths[e["topic"]], payload)
        future.result(timeout=30)  # block so publish order == send order
        counts[e["topic"]] += 1
        if (i + 1) % 100 == 0:
            print(f"published {i + 1}/{len(all_events)} "
                  f"({time.monotonic() - start:.0f}s elapsed)", flush=True)
        time.sleep(random.uniform(args.min_delay_seconds, args.max_delay_seconds))

    elapsed = time.monotonic() - start
    print(f"done: {counts}, total {sum(counts.values())} events in {elapsed:.0f}s", flush=True)


if __name__ == "__main__":
    main()

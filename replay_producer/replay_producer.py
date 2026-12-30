import argparse
import hashlib
import json
import os
import random
import time
from collections import Counter
from datetime import datetime, timedelta

from google.cloud import pubsub_v1, storage

TOPIC_FOR = {"laps": "f1-laps", "pit": "f1-pit", "weather": "f1-weather"}

# Fault injection settings. Targets are chosen by hashing the source line, so
# every run injects exactly the same faults into exactly the same records.
FAULTS = {
    "laps": ["duplicate", "extra_field", "out_of_order", "null_then_fix",
             "late_correction", "negative", "type_drift", "orphan"],
    "pit": ["duplicate", "negative", "type_drift", "orphan"],
}
PER_FAULT = {"laps": 5, "pit": 2}
DURATION_FIELD = {"laps": "lap_duration", "pit": "lane_duration"}
LATE_BY = 20          # how many source events a delayed message arrives after
ORPHAN_DRIVER = 999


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
    p.add_argument("--faults", action="store_true",
                   default=os.environ.get("FAULTS", "false").lower() == "true")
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


def _pick_targets(events):
    """Map event position -> fault name."""
    targets = {}
    for topic, faults in FAULTS.items():
        field, n = DURATION_FIELD[topic], PER_FAULT[topic]
        eligible = [
            i for i, e in enumerate(events)
            if e["topic"] == topic and json.loads(e["raw_bytes"]).get(field) is not None
        ]
        if len(eligible) < n * len(faults):
            raise ValueError(f"not enough {topic} events to inject faults")
        eligible.sort(key=lambda i: hashlib.md5(events[i]["raw_bytes"]).hexdigest())
        for j, i in enumerate(eligible[:n * len(faults)]):
            targets[i] = faults[j // n]
    return targets


def build_send_plan(events, inject_faults):
    """Return [(topic, payload_bytes)] in publish order.

    Every fault is designed so the clean record still wins in silver:
    valid-but-wrong versions are sent BEFORE the clean one, and invalid
    copies are extras that get quarantined or dead-lettered.
    """
    targets = _pick_targets(events) if inject_faults else {}
    plan = []  # (slot, topic, payload)
    for i, e in enumerate(events):
        topic, clean = e["topic"], e["raw_bytes"]
        fault = targets.get(i)
        if fault is None:
            plan.append((i, topic, clean))
            continue

        record = json.loads(clean)
        field = DURATION_FIELD[topic]
        value = record[field]
        late = i + LATE_BY + 0.5

        def changed(**kv):
            return json.dumps({**record, **kv}).encode("utf-8")

        if fault == "duplicate":
            plan += [(i, topic, clean), (i, topic, clean)]
        elif fault == "extra_field":
            plan += [(i, topic, changed(injected_note="extra")), (i, topic, clean)]
        elif fault == "out_of_order":
            plan.append((late, topic, clean))
        elif fault == "null_then_fix":
            plan += [(i, topic, changed(**{field: None})), (late, topic, clean)]
        elif fault == "late_correction":
            plan += [(i, topic, changed(**{field: value + 5.0})), (late, topic, clean)]
        elif fault == "negative":
            plan += [(i, topic, clean), (i, topic, changed(**{field: -abs(value)}))]
        elif fault == "type_drift":
            plan += [(i, topic, clean), (i, topic, changed(**{field: str(value)}))]
        elif fault == "orphan":
            plan += [(i, topic, clean), (i, topic, changed(driver_number=ORPHAN_DRIVER))]

    plan.sort(key=lambda p: p[0])  # stable sort keeps the pair order
    if inject_faults:
        summary = Counter((events[i]["topic"], f) for i, f in targets.items())
        for (topic, fault), count in sorted(summary.items()):
            print(f"fault {topic}/{fault}: {count}", flush=True)
    return [(topic, payload) for _, topic, payload in plan]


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

    plan = build_send_plan(all_events, args.faults)
    totals = Counter(topic for topic, _ in plan)

    if args.dry_run:
        print(f"DRY RUN -- faults={args.faults}, would publish: {dict(totals)}, "
              f"total {len(plan)}", flush=True)
        return

    publisher = pubsub_v1.PublisherClient()
    topic_paths = {ep: publisher.topic_path(project_id, name) for ep, name in TOPIC_FOR.items()}

    start = time.monotonic()
    for i, (topic, payload) in enumerate(plan):
        future = publisher.publish(topic_paths[topic], payload)
        future.result(timeout=30)  # block so publish order == send order
        if (i + 1) % 100 == 0:
            print(f"published {i + 1}/{len(plan)} "
                  f"({time.monotonic() - start:.0f}s elapsed)", flush=True)
        time.sleep(random.uniform(args.min_delay_seconds, args.max_delay_seconds))

    elapsed = time.monotonic() - start
    print(f"done: {dict(totals)}, total {len(plan)} messages in {elapsed:.0f}s", flush=True)


if __name__ == "__main__":
    main()
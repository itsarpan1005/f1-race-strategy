import base64
import json
import os
from datetime import datetime, timezone
from typing import Annotated, Optional

from flask import Flask, request, Response
from pydantic import BaseModel, ConfigDict, Field, ValidationError
from google.cloud import bigquery, storage
from google.api_core.exceptions import PreconditionFailed

PROJECT_ID = os.environ["PROJECT_ID"]
RAW_DATASET = os.environ.get("RAW_DATASET", "raw")
DEADLETTER_BUCKET = os.environ["DEADLETTER_BUCKET"]

bq_client = bigquery.Client(project=PROJECT_ID)
gcs_client = storage.Client(project=PROJECT_ID)
dlq_bucket = gcs_client.bucket(DEADLETTER_BUCKET)

app = Flask(__name__)

# Model-level strict=True is what catches real type drift (e.g. driver_number
# arriving as "1" instead of 1). Date/datetime fields need strict=False
# overridden per-field, because JSON has no date type -- a date can only ever
# arrive as a string, so strict mode would reject every legitimate message.

class LapEvent(BaseModel):
    model_config = ConfigDict(strict=True, extra="ignore")
    meeting_key: int
    session_key: int
    driver_number: int
    lap_number: int
    date_start: Optional[Annotated[datetime, Field(strict=False)]] = None
    lap_duration: Optional[float] = None


class PitEvent(BaseModel):
    model_config = ConfigDict(strict=True, extra="ignore")
    meeting_key: int
    session_key: int
    driver_number: int
    lap_number: int
    date: Annotated[datetime, Field(strict=False)]
    lane_duration: float
    stop_duration: Optional[float] = None


class WeatherEvent(BaseModel):
    model_config = ConfigDict(strict=True, extra="ignore")
    meeting_key: int
    session_key: int
    date: Annotated[datetime, Field(strict=False)]
    air_temperature: float
    track_temperature: float
    humidity: float
    rainfall: float
    wind_speed: float
    pressure: float


MODELS = {"laps": LapEvent, "pit": PitEvent, "weather": WeatherEvent}


def _dead_letter(topic, message_id, publish_time, raw_payload, reason):
    path = f"{topic}/dt={publish_time[:10]}/{message_id}.json"
    blob = dlq_bucket.blob(path)
    body = json.dumps({
        "reason": reason,
        "topic": topic,
        "message_id": message_id,
        "publish_time": publish_time,
        "raw_payload": raw_payload,
    })
    try:
        blob.upload_from_string(body, content_type="application/json", if_generation_match=0)
    except PreconditionFailed:
        pass


def _insert_raw(topic, raw_json, message_id, publish_time):
    table = f"{PROJECT_ID}.{RAW_DATASET}.{topic}"
    row = {
        "raw_json": raw_json,
        "loaded_at": datetime.now(timezone.utc).isoformat(),
        "pubsub_message_id": message_id,
        "publish_time": publish_time,
    }
    errors = bq_client.insert_rows_json(table, [row])
    if errors:
        raise RuntimeError(f"BigQuery insert errors: {errors}")


def _handle(topic):
    envelope = request.get_json(force=True)
    message = envelope["message"]
    message_id = message["messageId"]
    publish_time = message["publishTime"]

    try:
        raw_json = base64.b64decode(message["data"]).decode("utf-8")
        parsed = json.loads(raw_json)
    except Exception as e:
        _dead_letter(topic, message_id, publish_time, message.get("data", ""), f"decode_error: {e}")
        return Response(status=204)

    try:
        MODELS[topic].model_validate(parsed)
    except ValidationError as e:
        _dead_letter(topic, message_id, publish_time, raw_json, f"validation_error: {e.error_count()} field(s)")
        return Response(status=204)

    _insert_raw(topic, raw_json, message_id, publish_time)
    return Response(status=204)


@app.post("/push/laps")
def push_laps():
    return _handle("laps")


@app.post("/push/pit")
def push_pit():
    return _handle("pit")


@app.post("/push/weather")
def push_weather():
    return _handle("weather")


@app.errorhandler(Exception)
def on_error(e):
    app.logger.exception("transient failure, asking Pub/Sub to retry")
    return Response(status=500)


@app.get("/healthz")
def healthz():
    return {"status": "ok"}, 200


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.environ.get("PORT", 8080)))
#!/usr/bin/env python3
"""End-to-end smoke checks against a booted core-image-medtech QEMU guest.

Runs on the host. The guest's Mosquitto (1883) and clinician web UI (8080) are
reached through QEMU user-mode host forwards. Checks:

  1. medtech/vitals/latest delivers payloads that validate against the vitals
     schema pinned by the image (medtech-system.bb SRCREV).
  2. medtech/predictions/status reports "ok" (model loaded, not degraded).
  3. medtech/predictions/sepsis delivers predictions with the expected fields,
     and each one traces back to a vitals timestamp seen on the bus.
  4. The web UI answers /healthz and /api/state reports Connected with fresh
     vitals.

Writes a JSON report and exits non-zero on any failed check.
"""

from __future__ import annotations

import argparse
import json
import socket
import sys
import threading
import time
import urllib.error
import urllib.request
from typing import Any, Dict, List

import paho.mqtt.client as mqtt
from jsonschema import Draft7Validator

TOPIC_VITALS = "medtech/vitals/latest"
TOPIC_PREDICTION = "medtech/predictions/sepsis"
TOPIC_STATUS = "medtech/predictions/status"

# Fields edge-analytics adds to every prediction (src/__main__.py, mqtt_payload.serialize_prediction).
# Replace with schema validation once the prediction contract is published.
PREDICTION_REQUIRED = (
    "risk_score",
    "risk_level",
    "confidence",
    "timestamp_ms",
    "patient_id",
    "vitals_timestamp",
)
RISK_LEVELS = {"LOW", "MODERATE", "HIGH"}


class Collector:
    def __init__(self, validator: Draft7Validator) -> None:
        self.validator = validator
        self.lock = threading.Lock()
        self.vitals: List[Dict[str, Any]] = []
        self.vitals_errors: List[str] = []
        self.predictions: List[Dict[str, Any]] = []
        self.prediction_errors: List[str] = []
        self.status: Dict[str, Any] | None = None
        self.connected = threading.Event()

    def on_connect(self, client: mqtt.Client, _userdata: Any, _flags: Any, reason_code: Any, _props: Any) -> None:
        if reason_code == 0:
            client.subscribe([(TOPIC_VITALS, 1), (TOPIC_PREDICTION, 1), (TOPIC_STATUS, 1)])
            self.connected.set()

    def on_message(self, _client: mqtt.Client, _userdata: Any, msg: mqtt.MQTTMessage) -> None:
        try:
            payload = json.loads(msg.payload.decode("utf-8"))
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            with self.lock:
                target = self.vitals_errors if msg.topic == TOPIC_VITALS else self.prediction_errors
                target.append(f"{msg.topic}: not JSON ({exc})")
            return
        with self.lock:
            if msg.topic == TOPIC_VITALS:
                errors = sorted(self.validator.iter_errors(payload), key=lambda e: list(e.path))
                if errors:
                    self.vitals_errors.append("; ".join(f"{list(e.path)}: {e.message}" for e in errors[:5]))
                self.vitals.append(payload)
            elif msg.topic == TOPIC_PREDICTION:
                problem = check_prediction(payload)
                if problem:
                    self.prediction_errors.append(problem)
                self.predictions.append(payload)
            elif msg.topic == TOPIC_STATUS:
                self.status = payload


def check_prediction(p: Dict[str, Any]) -> str | None:
    missing = [k for k in PREDICTION_REQUIRED if k not in p]
    if missing:
        return f"prediction missing fields {missing}"
    if p["risk_level"] not in RISK_LEVELS:
        return f"prediction risk_level {p['risk_level']!r} not in {sorted(RISK_LEVELS)}"
    score = p["risk_score"]
    if not isinstance(score, (int, float)) or not 0 <= score <= 100:
        return f"prediction risk_score {score!r} outside 0..100"
    return None


def http_json(url: str, timeout: float = 5.0) -> Dict[str, Any]:
    with urllib.request.urlopen(url, timeout=timeout) as resp:  # noqa: S310 (fixed localhost URL)
        return json.loads(resp.read().decode("utf-8"))


def wait_for_port(host: str, port: int, deadline: float) -> None:
    while time.monotonic() < deadline:
        try:
            with socket.create_connection((host, port), timeout=3):
                return
        except OSError:
            time.sleep(2)
    raise TimeoutError(f"{host}:{port} not reachable")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--mqtt-port", type=int, required=True)
    ap.add_argument("--http-port", type=int, required=True)
    ap.add_argument("--vitals-schema", required=True, help="Path to the pinned vitals JSON Schema")
    ap.add_argument("--timeout", type=int, default=300, help="Seconds allowed for all checks to pass")
    ap.add_argument("--min-vitals", type=int, default=3)
    ap.add_argument("--min-predictions", type=int, default=2)
    ap.add_argument("--stale-limit-s", type=float, default=25.0, help="Max /api/state age_s (DATA_STALE_TIMEOUT_MS)")
    ap.add_argument("--report", required=True, help="Path for the JSON report")
    args = ap.parse_args()

    with open(args.vitals_schema, encoding="utf-8") as fh:
        schema = json.load(fh)
    Draft7Validator.check_schema(schema)
    collector = Collector(Draft7Validator(schema))

    deadline = time.monotonic() + args.timeout
    started = time.monotonic()
    failures: List[str] = []
    ui_state: Dict[str, Any] | None = None
    healthz: Dict[str, Any] | None = None

    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="device-os-e2e", clean_session=True)
    client.on_connect = collector.on_connect
    client.on_message = collector.on_message
    client.reconnect_delay_set(min_delay=1, max_delay=5)

    # A QEMU host forward accepts TCP before the guest service listens, so retry the MQTT connect itself.
    while not collector.connected.is_set() and time.monotonic() < deadline:
        try:
            wait_for_port(args.host, args.mqtt_port, deadline)
            client.connect(args.host, args.mqtt_port, keepalive=30)
            client.loop_start()
            collector.connected.wait(timeout=10)
            if not collector.connected.is_set():
                client.loop_stop()
                client.disconnect()
                time.sleep(3)
        except (OSError, TimeoutError):
            time.sleep(3)
    if not collector.connected.is_set():
        failures.append(f"MQTT broker not reachable on {args.host}:{args.mqtt_port}")
    else:
        print(f"[e2e] MQTT connected after {time.monotonic() - started:.0f}s", flush=True)

    base = f"http://{args.host}:{args.http_port}"
    done = False
    while not failures and time.monotonic() < deadline:
        try:
            healthz = http_json(f"{base}/healthz")
            ui_state = http_json(f"{base}/api/state")
        except (urllib.error.URLError, OSError, json.JSONDecodeError):
            pass
        with collector.lock:
            seen_ts = {v.get("timestamp") for v in collector.vitals}
            traced = [p for p in collector.predictions if p.get("vitals_timestamp") in seen_ts]
            done = (
                len(collector.vitals) >= args.min_vitals
                and len(traced) >= args.min_predictions
                and (collector.status or {}).get("status") == "ok"
                and bool(healthz and healthz.get("ok") is True)
                and bool(
                    ui_state
                    and ui_state.get("status") == "Connected"
                    and ui_state.get("vitals")
                    and (ui_state.get("age_s") is not None and ui_state["age_s"] <= args.stale_limit_s)
                )
            )
            if collector.vitals_errors or collector.prediction_errors:
                break
        if done:
            break
        time.sleep(5)

    client.loop_stop()
    client.disconnect()

    with collector.lock:
        failures += [f"vitals schema: {e}" for e in collector.vitals_errors[:5]]
        failures += [f"prediction: {e}" for e in collector.prediction_errors[:5]]
        seen_ts = {v.get("timestamp") for v in collector.vitals}
        traced = [p for p in collector.predictions if p.get("vitals_timestamp") in seen_ts]
        if not done and not failures:
            if len(collector.vitals) < args.min_vitals:
                failures.append(f"received {len(collector.vitals)} vitals, need {args.min_vitals}")
            if (collector.status or {}).get("status") != "ok":
                failures.append(f"edge-analytics status is {collector.status!r}, expected status=ok")
            if len(traced) < args.min_predictions:
                failures.append(
                    f"received {len(collector.predictions)} predictions ({len(traced)} traceable to vitals), "
                    f"need {args.min_predictions}"
                )
            if not (healthz and healthz.get("ok") is True):
                failures.append(f"/healthz returned {healthz!r}")
            if not (ui_state and ui_state.get("status") == "Connected" and ui_state.get("vitals")):
                summary = None if ui_state is None else {k: ui_state.get(k) for k in ("status", "age_s", "global_error")}
                failures.append(f"/api/state not Connected with vitals: {summary!r}")
            elif ui_state.get("age_s") is None or ui_state["age_s"] > args.stale_limit_s:
                failures.append(f"/api/state age_s {ui_state.get('age_s')!r} exceeds {args.stale_limit_s}s")

        report = {
            "result": "pass" if not failures else "fail",
            "elapsed_s": round(time.monotonic() - started, 1),
            "failures": failures,
            "vitals_received": len(collector.vitals),
            "predictions_received": len(collector.predictions),
            "predictions_traceable": len(traced),
            "edge_status": collector.status,
            "healthz": healthz,
            "ui_state": ui_state,
            "last_vitals": collector.vitals[-1] if collector.vitals else None,
            "last_prediction": collector.predictions[-1] if collector.predictions else None,
        }

    with open(args.report, "w", encoding="utf-8") as fh:
        json.dump(report, fh, indent=2, sort_keys=True)

    for f in failures:
        print(f"[e2e] FAIL: {f}", flush=True)
    if failures:
        return 1
    print(
        f"[e2e] PASS in {report['elapsed_s']}s: {report['vitals_received']} vitals, "
        f"{report['predictions_traceable']} traceable predictions, UI {ui_state.get('status')!r} "
        f"age_s={ui_state.get('age_s')}",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Fault scenarios that run inside the booted image, as root.

scripts/e2e-qemu.sh --scenarios injects this file, a unit that starts it and a
broker start delay into a copy of the rootfs; none of it ships. The broker only
accepts on-device clients, so the faults have to be driven from the device.

The publisher is stopped while the script publishes with its account, so there is
always one writer of medtech/vitals/latest. Results go to the serial console as
"SCENARIO PASS|FAIL <name>" lines, ending with "SCENARIO DONE".
"""

import json
import os
import subprocess
import sys
import time
import traceback
import urllib.error
import urllib.request

import paho.mqtt.client as mqtt

VITALS = "medtech/vitals/latest"
PREDICTIONS = "medtech/predictions/sepsis"
STATUS = "medtech/predictions/status"
PASSWORDS = "/var/lib/medtech/mqtt"
PIN = "/usr/share/medtech/contracts/contract-pin.json"
EDGE = "medtech-edge-analytics.service"
UI = "medtech-clinician-ui.service"
PUBLISHER = "medtech-vitals-publisher.service"
PUBLISHER_ENV = "/run/scenario-publisher.env"
PUBLISHER_DROPIN = f"/run/systemd/system/{PUBLISHER}.d/scenario.conf"

# Edge scores the median of this many samples, so a new patient has no score before.
FILTER_SAMPLES = 5

HEALTHY = {
    "hr": 78.0, "bp_sys": 121.0, "bp_dia": 79.0, "o2_sat": 98.0, "temperature": 36.9,
    "respiratory_rate": 15.0, "wbc": 7.2, "lactate": 0.9, "creatinine": 0.9,
    "altered_mentation": False, "sirs_score": 0, "qsofa_score": 0, "sepsis_stage": "none",
    "scenario": "healthy", "scenario_stage": "healthy", "quality": "good",
}  # fmt: skip
SHOCK = {
    "hr": 138.0, "bp_sys": 82.0, "bp_dia": 44.0, "o2_sat": 84.0, "temperature": 39.8,
    "respiratory_rate": 32.0, "wbc": 18.0, "lactate": 5.1, "creatinine": 3.4,
    "altered_mentation": True, "sirs_score": 4, "qsofa_score": 3, "sepsis_stage": "septic_shock",
    "scenario": "critical", "scenario_stage": "septic_shock", "quality": "good",
}  # fmt: skip


def say(line):
    print(f"SCENARIO {line}", flush=True)


def ui_state():
    with urllib.request.urlopen("http://127.0.0.1:8080/api/state", timeout=10) as resp:
        return json.loads(resp.read())


class Bedside:
    """A browser at the bedside: calls the UI like its page does and keeps the session cookie."""

    def __init__(self):
        self._open = urllib.request.build_opener(urllib.request.HTTPCookieProcessor()).open

    def post(self, path, **body):
        """Return the HTTP status."""
        url, headers = f"http://127.0.0.1:8080{path}", {"Content-Type": "application/json"}
        try:
            with self._open(urllib.request.Request(url, json.dumps(body).encode(), headers), timeout=20) as resp:
                return resp.status
        except urllib.error.HTTPError as exc:
            return exc.code

    def acknowledge(self, alarm):
        return self.post("/api/acknowledge", alarm_id=alarm["alarm_id"], patient_id=alarm["patient_id"])


def systemctl(*args):
    return subprocess.run(["systemctl", *args], check=True, capture_output=True, text=True).stdout.strip()


def unit(name, prop):
    return int(systemctl("show", name, "-p", prop, "--value"))


def wait_for(what, probe, timeout=60):
    deadline = time.monotonic() + timeout
    last = None
    while time.monotonic() < deadline:
        try:
            last = probe()
            if last:
                return last
        except (OSError, ValueError, TypeError) as exc:
            last = exc
        time.sleep(0.5)
    raise AssertionError(f"timed out after {timeout} s waiting for {what}; last: {last!r}")


def check(condition, message):
    if not condition:
        raise AssertionError(message)


def connect(account):
    client = mqtt.Client(client_id=f"scenario-{account}")
    with open(f"{PASSWORDS}/{account}.pw", encoding="utf-8") as fh:
        client.username_pw_set(account, fh.read().strip())
    client.connect_async("127.0.0.1", 1883)
    return client


class Device:
    def __init__(self):
        with open(PIN, encoding="utf-8") as fh:
            self.version = json.load(fh)["tag"].lstrip("v")
        self.predictions = []
        self.status = None
        self.last_ts = 0
        self.reader = connect("clinician-ui")
        self.reader.on_connect = lambda c, *_: c.subscribe([(PREDICTIONS, 1), (STATUS, 1)])
        self.reader.on_message = self.on_message
        self.writer = connect("vitals-publisher")
        self.reader.loop_start()
        self.writer.loop_start()

    def on_message(self, _client, _userdata, msg):
        payload = json.loads(msg.payload)
        if msg.topic == STATUS:
            self.status = payload["status"]
        else:
            self.predictions.append(payload)

    def vital(self, patient, base=HEALTHY, **overrides):
        self.last_ts = max(int(time.time() * 1000), self.last_ts + 200)
        return {
            "version": self.version,
            "timestamp": self.last_ts,
            "patient_id": patient,
            "sepsis_onset_ts": None,
            "source": "simulator",
            **base,
            **overrides,
        }

    def send_raw(self, payload):
        self.writer.publish(VITALS, payload, qos=1).wait_for_publish(10)

    def score(self, patient, base=HEALTHY, **overrides):
        """Send enough equal samples to fill edge's median filter; return the last one's score."""
        for _ in range(FILTER_SAMPLES):
            vital = self.vital(patient, base, **overrides)
            self.send_raw(json.dumps(vital))
        return self.score_of(vital)

    def score_of(self, vital):
        def find():
            return [p for p in self.predictions if p["vitals_timestamp"] == vital["timestamp"]]

        (prediction,) = wait_for(f"a prediction for {vital['patient_id']}", find)
        check(prediction["patient_id"] == vital["patient_id"], f"wrong patient: {prediction}")
        return prediction["risk_score"]


def ui_shows(patient):
    state = ui_state()
    return state if state["vitals"] and state["vitals"]["patient_id"] == patient else None


def alarms_shown(patient):
    """The patient's alarms on screen by label, or None while monitoring is unavailable."""
    alarms = ui_state()["alarms"]
    if not alarms["available"]:
        return None
    return {a["label"]: a for a in alarms["items"] if a["patient_id"] == patient}


def late_broker(dev):
    wait_for("edge to report ok", lambda: dev.status == "ok", 120)
    edge, broker = unit(EDGE, "ActiveEnterTimestampMonotonic"), unit("mosquitto.service", "ActiveEnterTimestampMonotonic")
    check(edge < broker, "edge started after the broker, so nothing was late")
    check(unit(EDGE, "NRestarts") == 0, "edge had to be restarted to reach the broker")
    wait_for("the publisher's vitals and risk on screen", lambda: ui_state()["prediction"]["available"], 120)
    return f"edge was up {(broker - edge) / 1e6:.0f} s before the broker"


def two_patients(dev):
    alone = dev.score("patient-a", HEALTHY)
    for i in range(3):
        shock = dev.score("patient-b", SHOCK, hr=134.0 + i)
    after_b = dev.score("patient-a", HEALTHY)
    check(shock - alone > 50, f"the scores are too close to compare: {alone}, {shock}")
    check(abs(after_b - alone) < 0.01, f"patient B changed patient A's score: {alone} -> {after_b}")
    dev.score("patient-b", SHOCK)
    wait_for("patient B's risk on screen", lambda: ui_shows("patient-b")["prediction"]["available"])
    systemctl("kill", "-s", "STOP", EDGE)
    try:
        dev.send_raw(json.dumps(dev.vital("patient-a")))
        state = wait_for("patient A's vitals", lambda: ui_shows("patient-a"))
        check(not state["prediction"]["available"], f"patient B's risk shown for patient A: {state['prediction']}")
    finally:
        systemctl("kill", "-s", "CONT", EDGE)
    dev.score("patient-a")
    wait_for("patient A's own risk", lambda: ui_shows("patient-a")["prediction"]["available"])


def bad_message(dev):
    dev.score("bad-message", hr=81.0)
    wait_for("the good sample", lambda: ui_shows("bad-message"))
    missing = dev.vital("bad-message", hr=82.0)
    del missing["bp_sys"]
    before = len(dev.predictions)
    for payload in ("{not json", json.dumps(missing), json.dumps(dev.vital("bad-message", hr=900.0))):
        dev.send_raw(payload)
        time.sleep(2)
        state = ui_state()
        check((state["status"], state["vitals"]["hr"]) == ("Connected", "81"), f"{payload[:40]}: {state}")
    check(len(dev.predictions) == before, "edge scored a rejected sample")
    dev.score("bad-message", hr=84.0)
    state = wait_for("the next good sample", lambda: (s := ui_state())["vitals"]["hr"] == "84" and s)
    check(state["global_error"] == "", f"error still shown: {state['global_error']}")


def alarms(dev):
    """Runs before stale_feed, which moves the sample clock ahead of edge's."""
    patient, label = "alarm-spo2", "Oxygen level low"
    dev.score(patient)
    dev.send_raw(json.dumps(dev.vital(patient, SHOCK)))
    dev.score(patient)
    check(alarms_shown(patient) == {}, f"one bad sample raised an alarm: {alarms_shown(patient)}")
    for _ in range(2):
        dev.send_raw(json.dumps(dev.vital(patient, o2_sat=84.0)))
    raised = wait_for("the alarm on screen", lambda: alarms_shown(patient))
    check({k: a["state"] for k, a in raised.items()} == {label: "ACTIVE_UNACKED"}, f"wrong alarms: {raised}")

    systemctl("kill", "-s", "KILL", EDGE)
    wait_for("the last will", lambda: dev.status == "degraded", 30)
    wait_for("systemd to bring edge back", lambda: dev.status == "ok", 120)
    check(wait_for("the alarm after the crash", lambda: alarms_shown(patient)) == raised, "the crash changed the alarm")

    dev.score(patient)
    wait_for("the alarm to latch", lambda: alarms_shown(patient)[label]["state"] == "LATCHED_UNACKED")
    # As an operator does, with the PIN typed twice. This restarts the UI.
    subprocess.run(
        ["medtech-bedside-user", "nurse-01"], input="271828\n271828\n", text=True, check=True, capture_output=True
    )
    wait_for("the UI to show the alarm again", lambda: alarms_shown(patient))
    bedside = Bedside()
    check(bedside.acknowledge(raised[label]) == 401, "acknowledged without signing in")
    check(bedside.post("/api/sign-in", user="nurse-01", pin="271828") == 200, "could not sign in")
    check(bedside.acknowledge(raised[label]) == 200, "the UI refused to acknowledge")
    wait_for("the alarm to end", lambda: alarms_shown(patient) == {})

    systemctl("kill", "-s", "STOP", EDGE)
    try:
        wait_for("alarm monitoring to be unavailable", lambda: not ui_state()["alarms"]["available"], 25)
    finally:
        systemctl("kill", "-s", "CONT", EDGE)
    wait_for("alarm monitoring to return", lambda: ui_state()["alarms"]["available"], 120)


def stopped_heart(dev):
    """A measured 0 is a stopped heart: it raises HIGH alarms instead of being rejected."""
    patient, labels = "alarm-arrest", {"Heart rate low", "Breathing rate low"}

    def send_stopped():
        dev.send_raw(json.dumps(dev.vital(patient, hr=0.0, respiratory_rate=0.0)))

    dev.score(patient)
    send_stopped()
    send_stopped()
    raised = wait_for("the alarms on screen", lambda: labels <= (shown := alarms_shown(patient)).keys() and shown)
    check({raised[label]["priority"] for label in labels} == {"HIGH"}, f"not HIGH: {raised}")
    # Edge scores the median of FILTER_SAMPLES, which is 0 from the third stopped sample.
    send_stopped()
    state = wait_for("no risk", lambda: (s := ui_shows(patient)) and not s["prediction"]["available"] and s)
    check(state["vitals"]["hr"] == "0", f"the stopped heart is not on screen: {state['vitals']}")
    dev.score(patient)
    wait_for("the risk to return", lambda: ui_shows(patient)["prediction"]["available"])


def stale_feed(dev):
    fresh = dev.score("stale-feed", HEALTHY)
    for _ in range(3):
        shock = dev.score("stale-feed", SHOCK)
    check(shock - fresh > 50, f"the scores are too close to compare: {fresh}, {shock}")
    state = wait_for("the stale mark", lambda: (s := ui_state())["status"] == "Stale Data" and s)
    check(not state["prediction"]["available"], "risk still shown for a stale feed")
    dev.last_ts += 120_000
    after = dev.score("stale-feed", HEALTHY)
    check(abs(after - fresh) < 0.01, f"score bridged the gap: {fresh} -> {after}")
    wait_for("the UI to recover", lambda: ui_state()["status"] == "Connected")
    return f"stale after {state['age_s']} s"


def edge_crash(dev):
    restarts = unit(EDGE, "NRestarts")
    dev.score("edge-crash")
    systemctl("kill", "-s", "KILL", EDGE)
    wait_for("the last will", lambda: dev.status == "degraded", 30)
    wait_for("systemd to bring edge back", lambda: dev.status == "ok", 120)
    check(unit(EDGE, "NRestarts") == restarts + 1, "edge was not restarted exactly once")
    dev.score("edge-crash")


def ui_hang(dev):
    """A frozen dashboard is alive for systemd until the watchdog notices."""
    restarts = unit(UI, "NRestarts")
    systemctl("kill", "-s", "STOP", UI)
    wait_for("the watchdog to restart the UI", lambda: unit(UI, "NRestarts") == restarts + 1, 180)
    wait_for("the UI to answer again", lambda: ui_state()["status"], 120)


def publisher_returns(dev):
    systemctl("start", PUBLISHER)
    ours = ("patient-", "bad-", "alarm-", "stale-", "edge-")
    wait_for(
        "the real publisher on screen",
        lambda: not (s := ui_state())["vitals"]["patient_id"].startswith(ours) and s["prediction"]["available"],
        120,
    )


def publisher_shows(scenario, level):
    """The screen state once it shows the real publisher's scenario at that risk level."""

    def probe():
        state = ui_state()
        shown = (state["vitals"]["scenario"], state["prediction"].get("level"))
        return state if shown == (scenario, level) else None

    return wait_for(f"{scenario} vitals with {level} risk on screen", probe, 120)


def high_risk(dev):
    """The shipped publisher, edge and UI take a critical patient to HIGH on screen."""
    shipped = publisher_shows("healthy", "LOW")["vitals"]["patient_id"]
    patient = "high-risk"
    # A later EnvironmentFile= wins over the shipped one. /run is gone after a reboot.
    os.makedirs(os.path.dirname(PUBLISHER_DROPIN), exist_ok=True)
    with open(PUBLISHER_ENV, "w", encoding="utf-8") as fh:
        fh.write(f"SCENARIO=critical\nPATIENT_ID={patient}\n")
    with open(PUBLISHER_DROPIN, "w", encoding="utf-8") as fh:
        fh.write(f"[Service]\nEnvironmentFile={PUBLISHER_ENV}\n")
    try:
        systemctl("daemon-reload")
        systemctl("restart", PUBLISHER)
        state = publisher_shows("critical", "HIGH")
        check(state["vitals"]["patient_id"] == patient, f"wrong patient on screen: {state['vitals']}")
        check(state["vitals"]["sepsis_stage"] == "septic_shock", f"wrong stage on screen: {state['vitals']}")
        check(int(state["prediction"]["risk"]) >= 70, f"HIGH with a low score: {state['prediction']}")
        scored = [p for p in dev.predictions if p["patient_id"] == patient]
        check(scored and all(p["risk_level"] == "HIGH" for p in scored), f"edge did not score HIGH: {scored}")
        wait_for("the sepsis alarm on screen", lambda: "Sepsis risk high" in alarms_shown(patient))
    finally:
        os.remove(PUBLISHER_DROPIN)
        os.remove(PUBLISHER_ENV)
        systemctl("daemon-reload")
        systemctl("restart", PUBLISHER)
    after = publisher_shows("healthy", "LOW")["vitals"]["patient_id"]
    check(after == shipped, f"the shipped patient did not return: {after}")
    return f"risk {state['prediction']['risk']}% on screen"


def main():
    failed = False
    dev = None
    scenarios = (
        late_broker, two_patients, bad_message, alarms, stopped_heart, stale_feed, edge_crash, ui_hang,
        publisher_returns, high_risk,
    )  # fmt: skip
    for scenario in scenarios:
        try:
            dev = dev or Device()
            detail = scenario(dev)
            say(f"PASS {scenario.__name__}" + (f": {detail}" if detail else ""))
            if scenario is late_broker:
                systemctl("stop", PUBLISHER)
        except Exception as exc:  # report every scenario, whatever breaks
            failed = True
            traceback.print_exc()
            say(f"FAIL {scenario.__name__}: {exc}")
    say("DONE")
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())

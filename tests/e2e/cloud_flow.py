#!/usr/bin/env python3
"""Check that what the QEMU device shows at the bedside reaches the cloud dashboard.

Run by scripts/e2e-qemu.sh --cloud once the device is connected. Passes when:
  1. readings the bedside dashboard showed are in the cloud with the same patient and
     values, and the latest cloud prediction was made from one of them;
  2. the cloud dashboard page shows that patient, fresh vitals and a risk level;
  3. with the cloud broker stopped, the bedside dashboard keeps updating, and the
     readings from the outage arrive in the cloud when it returns.
Each result is added to --report, which evidence_report.py adds to its checks.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import time
import urllib.request
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Callable, Dict, Iterator, List

from playwright.sync_api import Error as PlaywrightError
from playwright.sync_api import sync_playwright

CLOUD_BROKER = "telemetry-mqtt"  # container_name in medtech-telemetry-cloud docker-compose.yml


def get(url: str) -> Any:
    try:
        with urllib.request.urlopen(url, timeout=5) as resp:
            return json.load(resp)
    except (OSError, ValueError):
        return None


def bedside_values(row: Dict[str, Any]) -> Dict[str, str]:
    """A cloud row in the format of the device's /api/state."""
    return {
        "patient_id": row["patient_id"],
        "hr": f"{row['hr']:.0f}",
        "bp": f"{row['bp_sys']:.0f}/{row['bp_dia']:.0f}",
        "o2": f"{row['o2_sat']:.0f}",
        "temp": f"{row['temperature']:.1f}",
    }


@contextmanager
def check(report: Path, check_id: str) -> Iterator[List[str]]:
    """Record the result of one check. The body adds its detail to the yielded list."""
    detail: List[str] = []
    result = "fail"
    try:
        yield detail
        result = "pass"
    except BaseException as exc:
        detail[:] = [str(exc).removeprefix("[cloud] ") or type(exc).__name__]
        raise
    finally:
        with report.open("a", encoding="utf-8") as out:
            out.write(json.dumps({"id": check_id, "result": result, "detail": ", ".join(detail)}) + "\n")


class Flow:
    def __init__(self, device: str, cloud: str, timeout: int) -> None:
        self.device, self.cloud, self.timeout = device, cloud, timeout
        self.shown: Dict[int, Dict[str, Any]] = {}  # bedside readings by sample time
        self.stored: Dict[int, Dict[str, Any]] = {}  # cloud readings by sample time

    def poll(self) -> None:
        state = get(f"{self.device}/api/state") or {}
        if state.get("status") == "Connected" and state.get("vitals"):
            self.shown[state["vitals"]["timestamp"]] = state["vitals"]
        for row in get(f"{self.cloud}/api/v1/vitals?limit=100") or []:
            self.stored[row["timestamp"]] = row

    def wait(self, what: str, done: Callable[[], bool]) -> None:
        deadline = time.monotonic() + self.timeout
        while time.monotonic() < deadline:
            self.poll()
            if done():
                print(f"[cloud] ok: {what}", flush=True)
                return
            time.sleep(1)
        raise SystemExit(
            f"[cloud] FAIL after {self.timeout}s: {what}; bedside {sorted(self.shown)}, cloud {sorted(self.stored)}"
        )

    def both(self) -> List[int]:
        return sorted(self.shown.keys() & self.stored.keys())

    def prediction_matches(self) -> bool:
        pred = get(f"{self.cloud}/api/v1/predictions/latest") or {}
        reading = self.shown.get(pred.get("vitals_timestamp"))
        return bool(reading) and reading["patient_id"] == pred.get("patient_id")

    def compare_values(self) -> None:
        for ts in self.both():
            want = {k: self.shown[ts][k] for k in ("patient_id", "hr", "bp", "o2", "temp")}
            got = bedside_values(self.stored[ts])
            if want != got:
                raise SystemExit(f"[cloud] FAIL: reading {ts}: bedside {want}, cloud {got}")
        print(f"[cloud] ok: {len(self.both())} readings have the same patient and values on both sides", flush=True)


def check_page(url: str, screenshot: str) -> str:
    with sync_playwright() as p:
        browser = p.chromium.launch(executable_path=os.environ.get("PLAYWRIGHT_CHROMIUM_EXECUTABLE") or None)
        page = browser.new_page(viewport={"width": 1280, "height": 900})
        try:
            page.goto(url, wait_until="domcontentloaded", timeout=30_000)
            page.wait_for_function(
                "() => /^[0-9]+$/.test(document.getElementById('hrValue').textContent)"
                " && !document.body.classList.contains('stale')"
                " && document.getElementById('riskLevel').textContent !== '---'",
                timeout=60_000,
            )
            text = {i: page.locator(f"#{i}").inner_text() for i in ("patientId", "hrValue", "bpValue", "riskLevel")}
            print(f"[cloud] ok: the cloud dashboard shows {text}", flush=True)
            return f"{text['patientId']} HR {text['hrValue']} BP {text['bpValue']} risk {text['riskLevel']}"
        except PlaywrightError as exc:
            raise SystemExit(f"[cloud] FAIL: cloud dashboard: {str(exc).splitlines()[0]}") from exc
        finally:
            page.screenshot(path=screenshot, full_page=True)
            browser.close()


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--device-url", required=True)
    ap.add_argument("--cloud-url", default="http://127.0.0.1:3000")
    ap.add_argument("--timeout", type=int, default=180, help="Seconds for each step")
    ap.add_argument("--screenshot", required=True)
    ap.add_argument("--report", required=True, type=Path, help="JSON lines file that gets one result per check")
    args = ap.parse_args()

    flow = Flow(args.device_url, args.cloud_url, args.timeout)
    with check(args.report, "readings") as detail:
        flow.wait(
            "bedside readings and their prediction are in the cloud",
            lambda: len(flow.both()) >= 2 and flow.prediction_matches(),
        )
        flow.compare_values()
        detail.append(f"{len(flow.both())} readings match on both sides")
    with check(args.report, "dashboard") as detail:
        detail.append(check_page(args.cloud_url, args.screenshot))

    with check(args.report, "outage") as detail:
        subprocess.run(["docker", "stop", CLOUD_BROKER], check=True, stdout=subprocess.DEVNULL)
        before = set(flow.shown)
        flow.wait("the bedside keeps updating without the cloud", lambda: len(flow.shown.keys() - before) >= 3)
        # The first of these may have left before the broker stopped.
        outage = sorted(flow.shown.keys() - before)[1:]
        if flow.stored.keys() & set(outage):
            raise SystemExit("[cloud] FAIL: the outage did not stop delivery, so it proves nothing")
        detail.append(f"{len(flow.shown.keys() - before)} new readings with the cloud broker stopped")
    with check(args.report, "backlog") as detail:
        subprocess.run(["docker", "start", CLOUD_BROKER], check=True, stdout=subprocess.DEVNULL)
        flow.wait("readings from the outage arrive afterwards", lambda: set(outage) <= flow.stored.keys())
        flow.compare_values()
        detail.append(f"{len(flow.both())} readings match on both sides")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Render the clinician dashboard in headless Chromium and check what a clinician sees.

/api/state proves the backend; this proves the page: index.html and app.js load,
the EventSource stream renders, the status banner reads "Connected", vital tiles
show numbers, the data age is fresh, and the page logs no JavaScript errors.
Saves a full-page screenshot next to the report.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import sys

from playwright.sync_api import Error as PlaywrightError
from playwright.sync_api import sync_playwright


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--url", required=True, help="Dashboard URL, e.g. http://127.0.0.1:18080/")
    ap.add_argument("--timeout", type=int, default=60, help="Seconds for the page to show Connected")
    ap.add_argument("--screenshot", required=True)
    ap.add_argument("--report", required=True)
    args = ap.parse_args()

    failures: list[str] = []
    js_errors: list[str] = []
    seen: dict[str, str] = {}

    with sync_playwright() as p:
        # PLAYWRIGHT_CHROMIUM_EXECUTABLE lets a host reuse a preinstalled Chromium.
        browser = p.chromium.launch(executable_path=os.environ.get("PLAYWRIGHT_CHROMIUM_EXECUTABLE") or None)
        page = browser.new_page(viewport={"width": 1280, "height": 360})
        page.on("pageerror", lambda exc: js_errors.append(str(exc)))
        # Browsers request /favicon.ico on their own; the dashboard does not ship one.
        page.on(
            "response",
            lambda r: (
                js_errors.append(f"HTTP {r.status} {r.url}")
                if r.status >= 400 and not r.url.endswith("/favicon.ico")
                else None
            ),
        )
        page.on(
            "console",
            lambda msg: (
                js_errors.append(msg.text)
                if msg.type == "error" and not msg.text.startswith("Failed to load resource")
                else None
            ),
        )
        try:
            page.goto(args.url, wait_until="domcontentloaded", timeout=30_000)
            page.wait_for_function(
                "() => document.getElementById('status')?.textContent === 'Connected'"
                " && /^[0-9]+$/.test(document.getElementById('hr')?.textContent || '')",
                timeout=args.timeout * 1000,
            )
            for el in ("status", "hr", "bp", "o2", "temp", "rr", "sepsis", "age"):
                seen[el] = page.locator(f"#{el}").inner_text().strip()
        except PlaywrightError as exc:
            failures.append(f"dashboard did not render Connected with vitals: {exc}".splitlines()[0])
            for el in ("status", "hr", "error"):
                try:
                    seen[el] = page.locator(f"#{el}").inner_text(timeout=2000).strip()
                except PlaywrightError:
                    pass
        page.screenshot(path=args.screenshot, full_page=True)
        browser.close()

    if not failures:
        if not re.fullmatch(r"[0-9]+/[0-9]+", seen.get("bp", "")):
            failures.append(f"BP tile shows {seen.get('bp')!r}")
        age = re.fullmatch(r"([0-9]+)s ago", seen.get("age", ""))
        if not age or int(age.group(1)) > 25:
            failures.append(f"age shows {seen.get('age')!r}, expected fresh data")
    failures += [f"JavaScript error: {e}" for e in js_errors[:5]]

    with open(args.report, "w", encoding="utf-8") as fh:
        json.dump({"result": "fail" if failures else "pass", "failures": failures, "rendered": seen}, fh, indent=2)
    for f in failures:
        print(f"[ui] FAIL: {f}", flush=True)
    if failures:
        return 1
    print(f"[ui] PASS: dashboard shows {seen['status']!r}, HR {seen['hr']}, BP {seen['bp']}, {seen['age']}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())

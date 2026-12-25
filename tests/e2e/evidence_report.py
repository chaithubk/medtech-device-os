#!/usr/bin/env python3
"""Build the E2E validation evidence for one image: what was tested and what passed.

Inputs come from the e2e-qemu.sh log directory and the release artifact. Outputs:
  evidence.md    for the job summary and reviews
  evidence.html  self-contained page (dashboard screenshot embedded)
  evidence.png   screenshot of evidence.html, when Playwright is available

With --cloud-log-dir, the results of e2e-qemu.sh --cloud are added to the same
tables and count towards the overall result. A check without a result is "not run".

Versions come from the shipped artifact and from the recipes at the build
commit (the manifest's build_commit is the commit this job checked out).
"""

from __future__ import annotations

import argparse
import base64
import html
import json
import os
import re
import sys
from pathlib import Path
from typing import Any, Dict, List, Tuple

SERVICE_RECIPES = (
    ("Vitals publisher", "yocto/meta-medtech/recipes-services/medtech-vitals-publisher/medtech-vitals-publisher_1.0.bb"),
    ("Edge analytics", "yocto/meta-medtech/recipes-services/medtech-edge-analytics/medtech-edge-analytics_1.0.bb"),
    ("Clinician UI (web)", "yocto/meta-medtech/recipes-services/medtech-clinician-ui/medtech-clinician-ui_1.0.bb"),
    ("Telemetry contract", "yocto/meta-medtech/recipes-core/medtech-system/medtech-system.bb"),
)

CLOUD_CHECKS = (
    ("connect", "Cloud: device connects to broker"),
    ("readings", "Cloud: vitals and prediction arrive"),
    ("dashboard", "Cloud: dashboard shows live patient data"),
    ("outage", "Cloud: bedside keeps working in an outage"),
    ("backlog", "Cloud: outage readings arrive afterwards"),
    ("alarms", "Cloud: alarm history records a device alarm"),
    ("services", "Cloud: no device service failed or restarted"),
)


def load_json(path: Path) -> Dict[str, Any]:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}


def kv_file(path: Path) -> Dict[str, str]:
    out: Dict[str, str] = {}
    try:
        for line in path.read_text(encoding="utf-8").splitlines():
            m = re.match(r'^([A-Z_]+)="?(.*?)"?$', line.strip())
            if m:
                out[m.group(1)] = m.group(2)
    except OSError:
        pass
    return out


def recipe_pin(path: Path) -> Tuple[str, str]:
    text = path.read_text(encoding="utf-8") if path.is_file() else ""
    pv = re.search(r'^PV = "([^"]+)"', text, re.M)
    rev = re.search(r'^SRCREV = "([0-9a-f]{40})"', text, re.M)
    return (pv.group(1) if pv else "?", rev.group(1) if rev else "?")


def layer_pins(path: Path) -> List[Tuple[str, str, str]]:
    rows = []
    if path.is_file():
        for line in path.read_text(encoding="utf-8").splitlines():
            parts = line.split()
            if len(parts) == 4 and not line.startswith("#"):
                rows.append((parts[0], parts[2], parts[3]))
    return rows


def checks(report: Dict[str, Any], ui: Dict[str, Any], boot: Dict[str, Any]) -> List[Tuple[str, str, str]]:
    """(check, result, detail) rows."""
    rows: List[Tuple[str, str, str]] = []
    rows.append(("Bundle matches SHA256SUMS", "pass" if boot.get("checksum_verified") else "fail", boot.get("bundle_sha256", "")))
    started = boot.get("services_started_s")
    rows.append(
        (
            "MedTech services start (publisher, edge, UI)",
            "pass" if started is not None else "fail",
            f"{started}s after power-on" if started is not None else "not started",
        )
    )
    failed_units = boot.get("failed_units", [])
    rows.append(("No systemd unit failed at boot", "pass" if not failed_units else "fail", "; ".join(failed_units) or "none"))
    mode = report.get("broker_mode", boot.get("broker_mode", "?"))
    failures = report.get("failures", [])
    if mode == "device-only":
        exposed = any("off-device" in f for f in failures)
        rows.append(("Broker refuses off-device clients", "fail" if exposed else ("pass" if report else "not run"), "single-writer topics protected"))
    else:
        rows.append(("Vitals valid on the bus (pinned schema)", "pass" if report.get("vitals_received") else "fail", f"{report.get('vitals_received', 0)} messages"))
        rows.append(("Predictions trace to vitals", "pass" if report.get("predictions_traceable") else "fail", f"{report.get('predictions_traceable', 0)} predictions"))
    state = report.get("ui_state") or {}
    rows.append(
        (
            "UI backend Connected, fresh, updating",
            "pass" if report.get("result") == "pass" else ("fail" if report else "not run"),
            f"status={state.get('status')!s}, age_s={state.get('age_s')!s}, updates={report.get('ui_updates', 0)}",
        )
    )
    rendered = ui.get("rendered") or {}
    rows.append(
        (
            "Dashboard renders in Chromium",
            ui.get("result", "not run"),
            f"{rendered.get('status', '')} HR {rendered.get('hr', '-')} BP {rendered.get('bp', '-')} ({rendered.get('age', '-')})" if rendered else "",
        )
    )
    return rows


def cloud_checks(path: Path) -> List[Tuple[str, str, str]]:
    """(check, result, detail) rows from cloud-checks.jsonl."""
    results: Dict[str, Tuple[str, str]] = {}
    if path.is_file():
        for line in path.read_text(encoding="utf-8").splitlines():
            row = json.loads(line)
            detail = " ".join(row["detail"].split()).replace("|", "/")[:200]
            results[row["id"]] = (row["result"], detail)
    return [(name, *results.get(check, ("not run", ""))) for check, name in CLOUD_CHECKS]


def md_check(check: str, result: str, detail: str) -> str:
    """Table row for GitHub; the result stays on one line."""
    result = f"{'✅' if result == 'pass' else '❌'} {result}".replace(" ", "&nbsp;")
    return f"| {check} | {result} | {detail} |"


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--log-dir", required=True, type=Path)
    ap.add_argument("--manifest", type=Path, help="<image>-<machine>-manifest.json from the artifact")
    ap.add_argument("--cloud-log-dir", type=Path, help="Log directory of e2e-qemu.sh --cloud for the same bundle")
    ap.add_argument("--repo-root", required=True, type=Path)
    ap.add_argument("--run-url", default=os.environ.get("E2E_RUN_URL", ""))
    ap.add_argument("--render-png", action="store_true", help="Screenshot evidence.html with Playwright")
    args = ap.parse_args()

    log = args.log_dir
    report = load_json(log / "report.json")
    ui = load_json(log / "ui-report.json")
    boot = load_json(log / "boot.json")
    manifest = load_json(args.manifest) if args.manifest else {}
    release = kv_file(log / "medtech-release.txt")
    osrel = kv_file(log / "os-release.txt")

    rows = checks(report, ui, boot)
    if args.cloud_log_dir:
        rows += cloud_checks(args.cloud_log_dir / "cloud-checks.jsonl")
    overall = "PASS" if all(r[1] == "pass" for r in rows) else "FAIL"
    commit = manifest.get("build_commit") or manifest.get("commit") or os.environ.get("GITHUB_SHA", "?")

    identity = [
        ("Image", f"{manifest.get('image_name', release.get('MEDTECH_IMAGE_NAME', '?'))} ({manifest.get('machine', release.get('MEDTECH_MACHINE', '?'))})"),
        ("Image version (rootfs)", osrel.get("IMAGE_VERSION") or release.get("MEDTECH_IMAGE_VERSION", "?")),
        ("Build ID (rootfs)", osrel.get("BUILD_ID") or release.get("MEDTECH_BUILD_ID", "?")),
        ("Build commit", commit),
        ("Image build date (rootfs)", release.get("MEDTECH_BUILD_DATE", "?")),
        ("OS (rootfs)", osrel.get("PRETTY_NAME", "?")),
        ("Bundle", f"{boot.get('bundle', '?')} sha256 {boot.get('bundle_sha256', '?')}"),
        ("SSH mode", manifest.get("ssh_mode", "?")),
        ("Guest", f"qemu-system-aarch64 virt, cortex-a57, {boot.get('memory_mb', '?')} MB, TCG"),
        ("Tested at (UTC)", boot.get("tested_at", "?")),
    ]
    if args.run_url:
        identity.append(("CI run", args.run_url))
    services = [(name, *recipe_pin(args.repo_root / rel)) for name, rel in SERVICE_RECIPES]
    if args.cloud_log_dir:
        cloud = load_json(args.cloud_log_dir / "cloud.json")
        services.append(("Telemetry cloud (tested against, not in the image)", cloud.get("version", "?"), cloud.get("commit", "?")))
    layers = layer_pins(args.repo_root / "yocto/layers.lock")

    # Markdown
    md = [f"## QEMU E2E validation evidence: {overall}", "", "| | |", "|---|---|"]
    md += [f"| {k} | `{v}` |" for k, v in identity]
    md += ["", "| Check | Result | Detail |", "|---|---|---|"]
    md += [md_check(*row) for row in rows]
    md += ["", "| Component | Version | Commit |", "|---|---|---|"]
    md += [f"| {n} | {pv} | `{rev[:12]}` |" for n, pv, rev in services]
    md += [f"| Layer {n} | {br} | `{rev[:12]}` |" for n, br, rev in layers]
    if report.get("failures"):
        md += ["", "Failures:"] + [f"- {f}" for f in report["failures"]]
    (log / "evidence.md").write_text("\n".join(md) + "\n", encoding="utf-8")

    # HTML (self-contained)
    def table(head: List[str], body: List[Tuple[str, ...]], cls: str = "") -> str:
        th = "".join(f"<th>{html.escape(h)}</th>" for h in head)
        trs = "".join("<tr>" + "".join(f"<td>{html.escape(str(c))}</td>" for c in row) + "</tr>" for row in body)
        return f'<table class="{cls}"><thead><tr>{th}</tr></thead><tbody>{trs}</tbody></table>'

    shot = log / "dashboard.png"
    img = (
        f'<img alt="Clinician dashboard as rendered in CI" src="data:image/png;base64,{base64.b64encode(shot.read_bytes()).decode()}">'
        if shot.is_file()
        else "<p>No dashboard screenshot (browser check did not run).</p>"
    )
    check_rows = "".join(
        f'<tr><td>{html.escape(c)}</td><td class="{"ok" if r == "pass" else "bad"}">{html.escape(r)}</td><td>{html.escape(d)}</td></tr>'
        for c, r, d in rows
    )
    page = f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>QEMU E2E evidence {html.escape(commit[:12])}</title>
<style>
body{{font:14px/1.45 system-ui,sans-serif;margin:24px;color:#1b1f24;max-width:1100px}}
h1{{font-size:20px;margin:0 0 4px}} h2{{font-size:15px;margin:20px 0 6px}}
.verdict{{display:inline-block;padding:2px 10px;border-radius:4px;color:#fff;background:{'#1a7f37' if overall == 'PASS' else '#cf222e'}}}
table{{border-collapse:collapse;width:100%;margin:4px 0}} th,td{{border:1px solid #d0d7de;padding:4px 8px;text-align:left;vertical-align:top}}
th{{background:#f6f8fa}} td.ok{{color:#1a7f37;font-weight:600}} td.bad{{color:#cf222e;font-weight:600}}
td:nth-child(2),td:nth-child(3){{font-family:ui-monospace,monospace;font-size:12px}}
.checks td:nth-child(2){{font-family:inherit;font-size:14px}}
img{{width:100%;border:1px solid #d0d7de;margin-top:4px}}
</style></head><body>
<h1>QEMU E2E validation evidence <span class="verdict">{overall}</span></h1>
<h2>What was tested</h2>{table(["Field", "Value"], identity)}
<h2>What was validated</h2><table class="checks"><thead><tr><th>Check</th><th>Result</th><th>Detail</th></tr></thead><tbody>{check_rows}</tbody></table>
<h2>Components</h2>{table(["Component", "Version", "Commit"], [(n, pv, rev[:12]) for n, pv, rev in services] + [(f"Layer {n}", br, rev[:12]) for n, br, rev in layers])}
<h2>Clinician dashboard, rendered in headless Chromium during the run</h2>{img}
</body></html>
"""
    (log / "evidence.html").write_text(page, encoding="utf-8")

    if args.render_png:
        try:
            from playwright.sync_api import sync_playwright

            with sync_playwright() as p:
                browser = p.chromium.launch(executable_path=os.environ.get("PLAYWRIGHT_CHROMIUM_EXECUTABLE") or None)
                pg = browser.new_page(viewport={"width": 1150, "height": 900})
                pg.goto((log / "evidence.html").resolve().as_uri())
                pg.screenshot(path=str(log / "evidence.png"), full_page=True)
                browser.close()
        except Exception as exc:  # evidence.html is the record; the PNG is a convenience
            print(f"[evidence] could not render evidence.png: {exc}", file=sys.stderr)

    print(f"[evidence] {overall}: {log / 'evidence.html'}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())

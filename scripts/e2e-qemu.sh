#!/usr/bin/env bash
# Boot a packaged core-image-medtech bundle in QEMU (aarch64, TCG) and run the
# end-to-end smoke checks in tests/e2e/qemu_smoke.py against it.
#
# Usage:
#   scripts/e2e-qemu.sh --bundle artifacts/core-image-medtech-qemuarm64-bundle.tar.gz [options]
#
# Options:
#   --bundle PATH         Release bundle (tar.gz with payload/). Required.
#   --sums PATH           SHA256SUMS to verify the bundle against (default: next to bundle, if present).
#   --vitals-schema PATH  Vitals schema; default fetches the one pinned by medtech-system.bb SRCREV.
#   --log-dir DIR         Console log, report and service journal output (default: e2e-logs).
#   --memory-mb N         Guest RAM (default: 1024).
#   --boot-timeout S      Seconds for the MedTech services to start (default: 900).
#   --check-timeout S     Seconds for the smoke checks after boot (default: 300).
#   --broker MODE         device-only (default): assert the broker refuses off-device clients.
#                         external: validate vitals and predictions on the bus instead.
#   --scenarios           Run tests/e2e/device_scenarios.py inside the guest instead of the smoke
#                         checks, on a copy of the rootfs whose broker starts late. No evidence.
#   --cloud DIR           Deploy the medtech-telemetry-cloud checkout in DIR on this machine, connect
#                         the device with scripts/connect-cloud.sh and run tests/e2e/cloud_flow.py
#                         instead of the smoke checks. CLOUD_IMAGE names the image to deploy.
#                         Replaces the cloud data of that checkout. Writes cloud.json and
#                         cloud-checks.jsonl, which evidence_report.py adds to the smoke evidence.
#   --no-browser          Skip the headless Chromium dashboard check (tests/e2e/ui_browser_check.py).
#
# Requires: qemu-system-aarch64, python3 with tests/e2e/requirements.txt, curl, and
# for the browser check: python -m playwright install --with-deps chromium.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE=""
SUMS=""
SCHEMA=""
LOG_DIR="e2e-logs"
MEMORY_MB=1024
BOOT_TIMEOUT=900
CHECK_TIMEOUT=300
BROWSER_CHECK=1
BROKER_MODE=device-only
SCENARIOS=0
CLOUD_DIR=""
HTTP_PORT="${E2E_HTTP_PORT:-18080}"
MQTT_PORT="${E2E_MQTT_PORT:-11883}"
SSH_PORT="${E2E_SSH_PORT:-12222}"

log() { echo "[e2e-qemu] $*"; }
die() { echo "[e2e-qemu] ERROR: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bundle) BUNDLE="$2"; shift 2 ;;
    --sums) SUMS="$2"; shift 2 ;;
    --vitals-schema) SCHEMA="$2"; shift 2 ;;
    --log-dir) LOG_DIR="$2"; shift 2 ;;
    --memory-mb) MEMORY_MB="$2"; shift 2 ;;
    --boot-timeout) BOOT_TIMEOUT="$2"; shift 2 ;;
    --check-timeout) CHECK_TIMEOUT="$2"; shift 2 ;;
    --scenarios) SCENARIOS=1; shift ;;
    --cloud) CLOUD_DIR="$(realpath "$2")"; shift 2 ;;
    --no-browser) BROWSER_CHECK=0; shift ;;
    --broker) BROKER_MODE="$2"; shift 2 ;;
    -h|--help) sed -n '2,28p' "$0"; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ -f "$BUNDLE" ]] || die "bundle not found: ${BUNDLE:-<unset>}"
command -v qemu-system-aarch64 >/dev/null || die "qemu-system-aarch64 not installed"

mkdir -p "$LOG_DIR"
LOG_DIR="$(cd "$LOG_DIR" && pwd)"
CONSOLE_LOG="$LOG_DIR/console.log"
rm -f "$LOG_DIR/cloud-checks.jsonl" "$LOG_DIR/cloud.json"
WORK="$(mktemp -d)"
QEMU_PID=""
TAIL_PID=""
CHECKSUM_VERIFIED=false
BOOT_S=""
FAILED_UNITS=""
MANIFEST="$(find "$(dirname "$BUNDLE")" -maxdepth 1 -name '*-manifest.json' | head -n 1)"

# One result per line for tests/e2e/evidence_report.py --cloud-log-dir.
cloud_check() {
  python3 -c 'import json, sys; print(json.dumps(dict(zip(("id", "result", "detail"), sys.argv[1:]))))' \
    "$1" "$2" "$3" >> "$LOG_DIR/cloud-checks.jsonl"
}

cleanup() {
  [[ -n "$TAIL_PID" ]] && kill "$TAIL_PID" 2>/dev/null || true
  if [[ -n "$QEMU_PID" ]] && kill -0 "$QEMU_PID" 2>/dev/null; then
    kill "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
  fi
  if [[ -n "$CLOUD_DIR" ]]; then
    docker logs telemetry-mqtt > "$LOG_DIR/cloud-broker.log" 2>&1 || true
    docker logs telemetry-api > "$LOG_DIR/cloud-api.log" 2>&1 || true
    (cd "$CLOUD_DIR" && docker compose down -v) > /dev/null 2>&1 || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

# 1. Test exactly what ships: verify checksums before extracting.
BUNDLE="$(realpath "$BUNDLE")"
[[ -n "$SUMS" ]] || SUMS="$(dirname "$BUNDLE")/SHA256SUMS"
if [[ -n "$SUMS" && -f "$SUMS" ]]; then
  SUMS="$(realpath "$SUMS")"
  log "Verifying $(basename "$BUNDLE") against $SUMS"
  EXPECTED="$(grep " \*\?$(basename "$BUNDLE")\$" "$SUMS" || true)"
  [[ -n "$EXPECTED" ]] || die "$(basename "$BUNDLE") not listed in $SUMS"
  (cd "$(dirname "$BUNDLE")" && sha256sum -c - <<<"$EXPECTED") || die "bundle checksum mismatch"
  CHECKSUM_VERIFIED=true
else
  log "No SHA256SUMS next to the bundle; skipping checksum verification"
fi

tar -xzf "$BUNDLE" -C "$WORK"
KERNEL="$(find "$WORK" -type f -name 'Image*' | sort | head -n 1)"
ROOTFS="$(find "$WORK" -type f -name '*.ext4' | sort | head -n 1)"
DTB="$(find "$WORK" -type f -name '*qemuarm64*.dtb' | sort | head -n 1)"
[[ -n "$KERNEL" && -n "$ROOTFS" ]] || { find "$WORK" -type f | sort >&2; die "kernel or rootfs missing from bundle"; }
log "Kernel: ${KERNEL#"$WORK"/}"
log "Rootfs: ${ROOTFS#"$WORK"/}"
T_UNPACK=$SECONDS

# Identity of the rootfs under test, read from the image itself before it boots.
debugfs -R "cat /etc/medtech-release" "$ROOTFS" > "$LOG_DIR/medtech-release.txt" 2>/dev/null || true
debugfs -R "cat /usr/lib/os-release" "$ROOTFS" > "$LOG_DIR/os-release.txt" 2>/dev/null || true

# Test-only files for --scenarios, added to the extracted copy; the bundle is untouched.
inject_scenarios() {
  local units=/etc/systemd/system
  cat > "$WORK/late-broker.conf" <<'UNIT'
[Service]
ExecStartPre=/bin/sleep 30
UNIT
  cat > "$WORK/medtech-scenarios.service" <<'UNIT'
[Unit]
Description=MedTech fault scenarios (test only)
After=mosquitto.service medtech-clinician-ui.service medtech-vitals-publisher.service

[Service]
Type=exec
ExecStart=/usr/bin/python3 /opt/device_scenarios.py
StandardOutput=journal+console
StandardError=journal+console
UNIT
  debugfs -w -f - "$ROOTFS" > "$LOG_DIR/inject.log" 2>&1 <<CMDS
mkdir $units/mosquitto.service.d
write $WORK/late-broker.conf $units/mosquitto.service.d/late.conf
write $WORK/medtech-scenarios.service $units/medtech-scenarios.service
symlink $units/multi-user.target.wants/medtech-scenarios.service $units/medtech-scenarios.service
write $REPO_ROOT/tests/e2e/device_scenarios.py /opt/device_scenarios.py
CMDS
  debugfs -R "cat /opt/device_scenarios.py" "$ROOTFS" 2>/dev/null \
    | cmp -s - "$REPO_ROOT/tests/e2e/device_scenarios.py" || die "could not inject the scenarios (see inject.log)"
}
if [[ $SCENARIOS -eq 1 ]]; then inject_scenarios; fi

# The release image has no default login. Add a key made for this run, as a user does
# with the first-boot wizard or scripts/inject-ssh-key.sh, and start the cloud.
prepare_cloud() {
  local home=/home/medadmin
  ssh-keygen -q -t ed25519 -N '' -f "$WORK/ssh-key"
  debugfs -w -f - "$ROOTFS" > "$LOG_DIR/inject.log" 2>&1 <<CMDS
mkdir $home/.ssh
set_inode_field $home/.ssh mode 040700
set_inode_field $home/.ssh uid 1000
set_inode_field $home/.ssh gid 1000
write $WORK/ssh-key.pub $home/.ssh/authorized_keys
set_inode_field $home/.ssh/authorized_keys mode 0100600
set_inode_field $home/.ssh/authorized_keys uid 1000
set_inode_field $home/.ssh/authorized_keys gid 1000
CMDS
  log "Deploying the cloud from $CLOUD_DIR"
  (cd "$CLOUD_DIR" && scripts/deploy.sh --device) > "$LOG_DIR/cloud-deploy.log" 2>&1 \
    || { tail -n 40 "$LOG_DIR/cloud-deploy.log"; die "cloud deploy failed"; }
}
if [[ -n "$CLOUD_DIR" ]]; then
  CLOUD_VERSION="$(git -C "$CLOUD_DIR" describe --tags --exact-match 2> /dev/null || echo unreleased)"
  printf '{"version": "%s", "commit": "%s"}\n' "${CLOUD_VERSION#v}" "$(git -C "$CLOUD_DIR" rev-parse HEAD)" > "$LOG_DIR/cloud.json"
  prepare_cloud
fi

# Record what was tested and what passed; runs on success and on failure.
write_evidence() {
  [[ $SCENARIOS -eq 0 && -z "$CLOUD_DIR" ]] || return 0
  E_BUNDLE="$(basename "$BUNDLE")" \
  E_SHA="$(sha256sum "$BUNDLE" | cut -d' ' -f1)" \
  E_VERIFIED="$CHECKSUM_VERIFIED" \
  E_STARTED="$BOOT_S" \
  E_FAILED="$FAILED_UNITS" \
  E_BROKER="$BROKER_MODE" \
  E_MEM="$MEMORY_MB" \
  python3 - "$LOG_DIR/boot.json" <<'PY' || true
import json, os, re, sys, time
e = os.environ
json.dump({
    "bundle": e["E_BUNDLE"],
    "bundle_sha256": e["E_SHA"],
    "checksum_verified": e["E_VERIFIED"] == "true",
    "services_started_s": int(e["E_STARTED"]) if e["E_STARTED"] else None,
    "failed_units": [re.sub(r"\x1b\[[0-9;]*m", "", l).strip() for l in e["E_FAILED"].splitlines() if l.strip()],
    "broker_mode": e["E_BROKER"],
    "memory_mb": int(e["E_MEM"]),
    "tested_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
}, open(sys.argv[1], "w"), indent=2)
PY
  python3 "$REPO_ROOT/tests/e2e/evidence_report.py" \
    --log-dir "$LOG_DIR" --repo-root "$REPO_ROOT" ${MANIFEST:+--manifest "$MANIFEST"} --render-png || true
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" && -f "$LOG_DIR/evidence.md" ]]; then
    cat "$LOG_DIR/evidence.md" >> "$GITHUB_STEP_SUMMARY"
  fi
  write_timings
}

# Per-stage wall time for the job summary, so the cost of the smoke can be tuned.
# Stages that did not run (boot timeout, skipped browser check) show n/a.
write_timings() {
  [[ -n "${GITHUB_STEP_SUMMARY:-}" ]] || return 0
  local t_unpack="${T_UNPACK:-n/a}" t_boot="${BOOT_S:-n/a}" t_smoke="${T_SMOKE:-n/a}" t_ui="${T_UI:-n/a}"
  {
    echo ""
    echo "### E2E stage timings"
    echo ""
    echo "| Stage | Seconds |"
    echo "|---|---:|"
    echo "| Verify and unpack bundle | ${t_unpack} |"
    echo "| QEMU boot to services started | ${t_boot} |"
    echo "| MQTT and HTTP smoke checks | ${t_smoke} |"
    echo "| Dashboard browser check | ${t_ui} |"
    echo "| **Total e2e-qemu.sh** | **${SECONDS}** |"
  } >> "$GITHUB_STEP_SUMMARY"
}

# 2. Vitals schema pinned by the image, not whatever the contract repo's main holds.
if [[ -z "$SCHEMA" ]]; then
  SYSTEM_BB="$REPO_ROOT/yocto/meta-medtech/recipes-core/medtech-system/medtech-system.bb"
  CONTRACT_REV="$(sed -n 's/^SRCREV = "\([0-9a-f]\{40\}\)"/\1/p' "$SYSTEM_BB")"
  [[ -n "$CONTRACT_REV" ]] || die "could not read contract SRCREV from $SYSTEM_BB"
  SCHEMA="$WORK/vitals.schema.json"
  URL="https://raw.githubusercontent.com/chaithubk/medtech-telemetry-contract/${CONTRACT_REV}/schemas/vitals/vitals.schema.json"
  log "Fetching vitals schema at contract ${CONTRACT_REV:0:8}"
  curl -fsSL --retry 4 --retry-delay 5 -o "$SCHEMA" "$URL" || die "failed to fetch $URL"
fi
cp "$SCHEMA" "$LOG_DIR/vitals.schema.json"

# 3. Boot headless; serial console goes to a file the checks can read.
QEMU_CMD=(
  qemu-system-aarch64
  -machine virt
  -cpu cortex-a57
  -smp 4
  -m "$MEMORY_MB"
  -kernel "$KERNEL"
  -drive "id=disk0,file=$ROOTFS,if=none,format=raw"
  -device "virtio-blk-pci,drive=disk0,romfile="
  -device "virtio-net-pci,netdev=net0,romfile="
  -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${HTTP_PORT}-:8080,hostfwd=tcp:127.0.0.1:${MQTT_PORT}-:1883,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22"
  -object "rng-random,filename=/dev/urandom,id=rng0"
  -device "virtio-rng-pci,rng=rng0"
  -display none
  -monitor none
  -serial "file:$CONSOLE_LOG"
  -append "root=/dev/vda rw console=ttyAMA0,115200 systemd.show_status=1"
)
[[ -n "$DTB" ]] && QEMU_CMD+=( -dtb "$DTB" )
printf '%q ' "${QEMU_CMD[@]}" > "$LOG_DIR/qemu-cmd.txt"

# multi-user.target is not the readiness signal: on an unprovisioned image the
# first-boot SSH key wizard (firstboot-ssh-setup.service, WantedBy=multi-user.target,
# TimeoutStartSec=0) blocks it until a key is typed on the console. The MedTech
# services do not depend on it, so wait for them instead.
REQUIRED_UNITS=(
  "MedTech Edge Analytics"
  "MedTech Vitals Publisher"
  "MedTech Clinician UI"
)

: > "$CONSOLE_LOG"
log "Booting QEMU (${MEMORY_MB} MB, TCG); systemd status lines follow"
BOOT_START=$SECONDS
"${QEMU_CMD[@]}" &
QEMU_PID=$!

# Stream systemd status lines so the CI log shows boot progress.
tail -n +1 -F "$CONSOLE_LOG" 2>/dev/null > >(
  sed -u 's/\x1b\[[0-9;]*m//g' \
    | grep --line-buffered -E '\[ *(OK|FAILED|DEPEND|TIME) *\]|Kernel panic|mqtt-provision' \
    | sed -u 's/^/[console] /'
) &
TAIL_PID=$!

units_started() {
  local u
  # With a key in place there is no first-boot wizard, so the login prompt ends the
  # status lines early. Ask the dashboard, which starts last.
  if [[ -n "$CLOUD_DIR" ]]; then
    curl -fsS -m 5 -o /dev/null "http://127.0.0.1:${HTTP_PORT}/healthz" 2> /dev/null
    return
  fi
  for u in "${REQUIRED_UNITS[@]}"; do
    grep -q "Started ${u}" <(sed 's/\x1b\[[0-9;]*m//g' "$CONSOLE_LOG") || return 1
  done
}

until units_started; do
  if ! kill -0 "$QEMU_PID" 2>/dev/null; then
    kill "$TAIL_PID" 2>/dev/null || true
    die "QEMU exited during boot"
  fi
  if (( SECONDS - BOOT_START > BOOT_TIMEOUT )); then
    kill "$TAIL_PID" 2>/dev/null || true
    for u in "${REQUIRED_UNITS[@]}"; do
      grep -q "Started ${u}" <(sed 's/\x1b\[[0-9;]*m//g' "$CONSOLE_LOG") || log "not started: ${u}"
    done
    write_evidence
    die "MedTech services not started within ${BOOT_TIMEOUT}s"
  fi
  sleep 5
done
BOOT_S=$(( SECONDS - BOOT_START ))
kill "$TAIL_PID" 2>/dev/null || true
log "MedTech services started ${BOOT_S}s after power-on"
if grep -q "Provisioning wizard is WAITING" "$CONSOLE_LOG"; then
  log "First-boot SSH provisioning is waiting on the console (expected on an unprovisioned image)"
fi

if [[ $SCENARIOS -eq 1 ]]; then
  log "Waiting for the fault scenarios"
  RESULTS="$LOG_DIR/scenarios.txt"
  SCENARIO_START=$SECONDS
  while :; do
    sed 's/\x1b\[[0-9;]*m//g' "$CONSOLE_LOG" | tr -d '\r' \
      | grep -oE 'SCENARIO (PASS|FAIL|DONE).*' > "$RESULTS" || true
    if grep -q '^SCENARIO DONE' "$RESULTS"; then break; fi
    kill -0 "$QEMU_PID" 2>/dev/null || die "QEMU exited during the scenarios"
    (( SECONDS - SCENARIO_START <= CHECK_TIMEOUT )) || { cat "$RESULTS"; die "scenarios not done within ${CHECK_TIMEOUT}s"; }
    sleep 3
  done
  cat "$RESULTS"
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    { echo ""; echo "### Fault scenarios on the image"; echo ""; sed -n 's/^SCENARIO \(PASS\|FAIL\)/- \1/p' "$RESULTS"; } >> "$GITHUB_STEP_SUMMARY"
  fi
  if grep -q '^SCENARIO FAIL' "$RESULTS"; then die "fault scenarios failed (see $CONSOLE_LOG)"; fi
  if grep -E '\[FAILED\]' "$CONSOLE_LOG"; then die "systemd units failed"; fi
  log "PASS: fault scenarios"
  exit 0
fi

if [[ -n "$CLOUD_DIR" ]]; then
  guest() {
    ssh -n -i "$WORK/ssh-key" -p "$SSH_PORT" -o ConnectTimeout=20 -o BatchMode=yes -o StrictHostKeyChecking=accept-new \
      -o UserKnownHostsFile="$WORK/known_hosts" medadmin@127.0.0.1 "$@" 2>> "$LOG_DIR/ssh.log"
  }
  # The device raises "no vitals" on its own when the publisher stops. Both ends of that
  # alarm must appear in the cloud's history.
  alarm_history() {
    local events="http://127.0.0.1:3000/api/v1/alarms/events?limit=20" before event
    before="$(curl -fsS "$events" | jq 'map(.id) | max // 0')" \
      || { cloud_check alarms fail "the cloud has no alarm history"; return 1; }
    for event in RAISED ENDED; do
      if [[ $event == RAISED ]]; then guest sudo systemctl stop medtech-vitals-publisher
      else guest sudo systemctl start medtech-vitals-publisher; fi
      for _ in $(seq 1 60); do
        if curl -fsS "$events" | jq -e --argjson before "$before" --arg event "$event" \
          'any(.[]; .id > $before and .event == $event and .condition == "VITALS_STALE")' > /dev/null; then continue 2; fi
        sleep 1
      done
      cloud_check alarms fail "no $event event for VITALS_STALE in the cloud"
      return 1
    done
    cloud_check alarms pass "VITALS_STALE raised and ended"
    log "ok: the cloud's alarm history shows VITALS_STALE raised and ended"
  }
  for _ in $(seq 1 24); do
    if guest true; then break; fi
    sleep 5
  done
  bash "$REPO_ROOT/scripts/connect-cloud.sh" "$CLOUD_DIR/device-access/device" --ssh-port "$SSH_PORT" --key "$WORK/ssh-key" \
    --known-hosts "$WORK/known_hosts" \
    || { cloud_check connect fail "connect-cloud.sh failed"; die "could not connect the device to the cloud"; }
  cloud_check connect pass "TLS, with the login that the cloud issued"
  python3 "$REPO_ROOT/tests/e2e/cloud_flow.py" --device-url "http://127.0.0.1:${HTTP_PORT}" \
    --timeout "$CHECK_TIMEOUT" --screenshot "$LOG_DIR/cloud-dashboard.png" \
    --report "$LOG_DIR/cloud-checks.jsonl" || FLOW_FAILED=1
  [[ -n "${FLOW_FAILED:-}" ]] || alarm_history || FLOW_FAILED=1
  guest sudo journalctl -b --no-pager > "$LOG_DIR/device-journal.log" || true
  if [[ -n "${FLOW_FAILED:-}" ]]; then
    grep medtech-cloud-bridge "$LOG_DIR/device-journal.log" | tail -n 30 || true
    docker logs --tail 30 telemetry-mqtt 2>&1 || true
  fi
  [[ -z "${FLOW_FAILED:-}" ]] || die "device data did not reach the cloud"
  FAILED_UNITS="$(guest systemctl list-units --failed --no-legend --plain)" || die "could not read the unit states"
  [[ -z "$FAILED_UNITS" ]] || { cloud_check services fail "$FAILED_UNITS"; die "systemd units failed: $FAILED_UNITS"; }
  # The longest watchdog is 3 minutes: stay up past it, then no service may have restarted.
  log "Waiting until the device has been up for 200 s"
  guest 'while read -r up _ < /proc/uptime && [ "${up%.*}" -lt 200 ]; do sleep 5; done' || die "lost the device"
  RESTARTS="$(guest systemctl show -p Id,NRestarts mosquitto medtech-cloud-bridge medtech-vitals-publisher \
    medtech-edge-analytics medtech-clinician-ui)" || die "could not read the restart counts"
  if grep -q 'NRestarts=[1-9]' <<< "$RESTARTS"; then
    echo "$RESTARTS"
    cloud_check services fail "$(tr '\n' ' ' <<< "$RESTARTS")"
    die "a service restarted on its own"
  fi
  cloud_check services pass "up for more than 200 s"
  log "PASS: device to cloud"
  exit 0
fi

# 4. Service-level checks over MQTT and HTTP.
set +e
SMOKE_START=$SECONDS
python3 "$REPO_ROOT/tests/e2e/qemu_smoke.py" \
  --mqtt-port "$MQTT_PORT" \
  --http-port "$HTTP_PORT" \
  --vitals-schema "$SCHEMA" \
  --broker "$BROKER_MODE" \
  --timeout "$CHECK_TIMEOUT" \
  --report "$LOG_DIR/report.json"
SMOKE_RC=$?
T_SMOKE=$(( SECONDS - SMOKE_START ))

# 5. What a clinician sees: render the dashboard in headless Chromium.
UI_RESULT=skipped
if [[ $SMOKE_RC -eq 0 && $BROWSER_CHECK -eq 1 ]]; then
  UI_START=$SECONDS
  UI_RESULT=fail
  python3 "$REPO_ROOT/tests/e2e/ui_browser_check.py" \
    --url "http://127.0.0.1:${HTTP_PORT}/" \
    --screenshot "$LOG_DIR/dashboard.png" \
    --report "$LOG_DIR/ui-report.json" && UI_RESULT=pass
  T_UI=$(( SECONDS - UI_START ))
fi
set -e

# 6. Any unit that failed during boot fails the run, even if the checks passed.
FAILED_UNITS="$(grep -E '\[FAILED\]' "$CONSOLE_LOG" || true)"
if [[ -n "$FAILED_UNITS" ]]; then
  echo "$FAILED_UNITS" > "$LOG_DIR/failed-units.txt"
  log "Units failed during boot:"
  echo "$FAILED_UNITS"
fi

write_evidence

[[ $SMOKE_RC -eq 0 ]] || die "smoke checks failed (see $LOG_DIR/report.json)"
[[ "$UI_RESULT" != fail ]] || die "dashboard check failed (see $LOG_DIR/ui-report.json and dashboard.png)"
[[ -z "$FAILED_UNITS" ]] || die "systemd units failed during boot"
log "PASS"

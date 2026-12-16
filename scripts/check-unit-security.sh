#!/usr/bin/env bash
# Fail when a MedTech service unit's sandbox weakens.
#
# Runs `systemd-analyze security --offline=yes` on every shipped service unit and
# fails if its exposure level is above the threshold (0 = fully sandboxed, 10 =
# unsandboxed). Offline analysis reads the unit file only, so it needs no boot.
# Needs systemd >= 252 (Ubuntu 24.04 runners ship 255; scarthgap ships 255).
#
# Usage: bash scripts/check-unit-security.sh [--threshold N]   # as shown by systemd-analyze, default 2.0
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
THRESHOLD="2.0"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --threshold) THRESHOLD="${2:?--threshold needs a number}"; shift 2 ;;
    -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

if ! command -v systemd-analyze > /dev/null; then
  echo "::error::systemd-analyze not found" >&2; exit 2
fi
VERSION="$(systemd-analyze --version | awk 'NR==1 {print $2}')"
if (( VERSION < 252 )); then
  echo "::error::systemd-analyze security --offline needs systemd >= 252 (found ${VERSION})" >&2; exit 2
fi

# systemd-analyze shows the exposure level as 0.0-10.0 but takes --threshold on a 0-100 scale.
THRESHOLD_ARG="$(awk -v t="$THRESHOLD" 'BEGIN { printf "%d", t * 10 + 0.5 }')"

shopt -s nullglob
UNITS=("$ROOT"/yocto/meta-medtech/recipes-services/*/files/*.service)
if [[ ${#UNITS[@]} -eq 0 ]]; then
  echo "::error::no service units found under recipes-services" >&2; exit 2
fi

FAILED=0
printf '%-36s %s\n' "UNIT" "EXPOSURE"
for unit in "${UNITS[@]}"; do
  # systemd-analyze names the unit after the file, so use the real file name.
  name="$(basename "$unit")"
  if out="$(systemd-analyze security --offline=yes --threshold="$THRESHOLD_ARG" "$unit" 2>&1)"; then
    status=ok
  else
    status=FAIL; FAILED=1
  fi
  level="$(printf '%s\n' "$out" | sed -n 's/.*Overall exposure level for [^:]*: \([0-9.]*\) .*/\1/p' | tail -n1)"
  printf '%-36s %s (%s, limit %s)\n' "$name" "${level:-?}" "$status" "$THRESHOLD"
  if [[ "$status" == FAIL ]]; then
    printf '%s\n' "$out" | grep -E '✗' | sed 's/^/    /' || true
  fi
done

if [[ "$FAILED" -ne 0 ]]; then
  echo "::error::A service unit exceeds the systemd-analyze security threshold ${THRESHOLD}."
  exit 1
fi
echo "All service units are within the sandbox threshold ${THRESHOLD}."

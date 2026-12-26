#!/usr/bin/env bash
# Remove superseded objects from the sstate cache before saving it to the GitHub Actions
# cache. There is no public sstate mirror (SSTATE_MIRRORS in local.conf.sample), so every
# object was built by this repo and only older duplicates per task are dropped.
#
# Usage: ci-sstate-prune.sh <sstate-dir> <budget-gb>
# Prints save=true|false and size_mb=<n> lines for $GITHUB_OUTPUT.
set -euo pipefail

SSTATE_DIR="$1"
BUDGET_GB="$2"

if [[ ! -d "$SSTATE_DIR" ]]; then
  echo "No sstate dir at $SSTATE_DIR" >&2
  echo "save=false"
  echo "size_mb=0"
  exit 0
fi

python3 "$(dirname "$SSTATE_DIR")/poky/scripts/sstate-cache-management.py" \
  --cache-dir="$SSTATE_DIR" --remove-duplicated -y >&2
find "$SSTATE_DIR" -type d -empty -delete 2>/dev/null || true

size_mb=$(( $(du -sb "$SSTATE_DIR" | cut -f1) / 1024 / 1024 ))
budget_mb=$(( BUDGET_GB * 1024 ))
echo "Pruned sstate size: ${size_mb} MB (budget ${budget_mb} MB)" >&2

echo "Largest recipes in the pruned cache:" >&2
find "$SSTATE_DIR" -type f -name 'sstate:*' -printf '%s %f\n' \
  | awk '{split($2, a, ":"); s[a[2]] += $1} END {for (k in s) printf "%8.1f MB  %s\n", s[k]/1048576, k}' \
  | sort -rn | awk 'NR <= 15' >&2 || true

if (( size_mb > budget_mb )); then
  echo "::warning::Pruned sstate (${size_mb} MB) exceeds the ${BUDGET_GB} GB budget; not saving it to the Actions cache." >&2
  echo "save=false"
else
  echo "save=true"
fi
echo "size_mb=${size_mb}"

#!/usr/bin/env bash
# Summarise BitBake buildstats: the slowest tasks and the sstate hit rate.
# Usage: ci-buildstats-report.sh <build-dir> [top-n]
set -euo pipefail

BUILD_DIR="$1"
TOP_N="${2:-15}"

stats_root="$(find "$BUILD_DIR/tmp/buildstats" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort | tail -n 1 || true)"
if [[ -z "$stats_root" ]]; then
  echo "No buildstats found under $BUILD_DIR/tmp/buildstats"
  exit 0
fi

echo "## Yocto build timing (${stats_root##*/})"
echo ""
echo "| Seconds | Recipe | Task |"
echo "|---:|---|---|"
find "$stats_root" -mindepth 2 -maxdepth 2 -type f -name 'do_*' -print0 \
  | while IFS= read -r -d '' f; do
      secs="$(grep -m1 -E '^Elapsed time:' "$f" | awk '{print $3}')"
      [[ -n "$secs" ]] && printf '%s %s %s\n' "$secs" "$(basename "$(dirname "$f")")" "$(basename "$f")"
    done \
  | sort -rn | awk -v n="$TOP_N" 'NR <= n' \
  | awk '{printf "| %.0f | %s | %s |\n", $1, $2, $3}'

real=$(find "$stats_root" -mindepth 2 -maxdepth 2 -type f -name 'do_*' ! -name '*_setscene' | wc -l)
setscene=$(find "$stats_root" -mindepth 2 -maxdepth 2 -type f -name 'do_*_setscene' | wc -l)
echo ""
echo "Tasks executed: ${real}; restored from sstate (setscene): ${setscene}"
if [[ -f "$BUILD_DIR/build.log" ]]; then
  grep 'Sstate summary' "$BUILD_DIR/build.log" | tail -n 1 || true
fi

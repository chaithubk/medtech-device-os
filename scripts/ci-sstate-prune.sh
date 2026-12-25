#!/usr/bin/env bash
# Shrink the sstate cache to what this repo actually builds, before saving it to the
# GitHub Actions cache.
#
# Objects fetched from the public Yocto sstate mirror are dropped (they can be fetched
# again for free); objects for recipes that ran real tasks in this build are kept, as
# are objects restored from the previous cache. Older duplicate objects per task are
# removed with poky's sstate-cache-management.sh when available.
#
# Usage: ci-sstate-prune.sh <build-dir> <sstate-dir> <restored-list-file> <budget-gb>
# Prints save=true|false and size_mb=<n> lines for $GITHUB_OUTPUT.
set -euo pipefail

BUILD_DIR="$1"
SSTATE_DIR="$2"
RESTORED_LIST="$3"
BUDGET_GB="$4"

if [[ ! -d "$SSTATE_DIR" ]]; then
  echo "No sstate dir at $SSTATE_DIR" >&2
  echo "save=false"
  echo "size_mb=0"
  exit 0
fi

# PNs that executed at least one real (non-setscene) task in this build.
declare -A built=()
for stats_root in "$BUILD_DIR"/tmp/buildstats/*/; do
  [[ -d "$stats_root" ]] || continue
  for pf_dir in "$stats_root"*/; do
    [[ -d "$pf_dir" ]] || continue
    if [[ -n "$(find "$pf_dir" -maxdepth 1 -type f -name 'do_*' \
         ! -name '*_setscene' ! -name 'do_rm_work*' ! -name 'do_build' -print -quit)" ]]; then
      pf="$(basename "$pf_dir")"
      pn="$(echo "$pf" | sed -E 's/-[^-]+-r[0-9][0-9.]*$//')"
      built["$pn"]=1
    fi
  done
done
echo "Recipes built locally this run: ${#built[@]}" >&2

declare -A restored=()
if [[ -f "$RESTORED_LIST" ]]; then
  while IFS= read -r f; do restored["$f"]=1; done < "$RESTORED_LIST"
fi
echo "Objects restored from previous cache: ${#restored[@]}" >&2

dropped=0
while IFS= read -r -d '' f; do
  rel="${f#"$SSTATE_DIR"/}"
  [[ -n "${restored[$rel]:-}" ]] && continue
  name="$(basename "$f")"
  # sstate:<PN>:<arch>:<PV>:<PR>:<pkgarch>:<version>:<hash>_<task>.tar.zst[.siginfo]
  pn="$(echo "$name" | cut -d: -f2)"
  if [[ "$name" == sstate:* && -z "${built[$pn]:-}" ]]; then
    rm -f "$f"
    dropped=$((dropped + 1))
  fi
done < <(find "$SSTATE_DIR" -type f -print0)
echo "Dropped ${dropped} objects fetched from the public mirror" >&2

MGMT="$(dirname "$BUILD_DIR")/poky/scripts/sstate-cache-management.sh"
if [[ -x "$MGMT" ]]; then
  "$MGMT" --cache-dir="$SSTATE_DIR" --remove-duplicated -y >&2 || echo "sstate-cache-management.sh failed; keeping duplicates" >&2
fi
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

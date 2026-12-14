#!/usr/bin/env bash
# Runner footprint telemetry for the Image build job.
#
#   ci-runner-telemetry.sh mark <phase>   record time and disk at the end of a phase
#   ci-runner-telemetry.sh sizes          record build tree sizes (call before cleanup)
#   ci-runner-telemetry.sh report         write the Markdown report to $GITHUB_STEP_SUMMARY
#
# Data lives in $RUNNER_TEMP/telemetry. Every subcommand exits 0: telemetry must
# never fail a build. Optional inputs for report: CACHE_HIT_KEY, SSTATE_BUDGET_GB,
# GH_TOKEN (repo visibility and Actions cache usage; needs actions: read).
set -uo pipefail

DIR="${RUNNER_TEMP:-/tmp}/telemetry"
MARKS="$DIR/marks.tsv"
SIZES="$DIR/sizes.tsv"
OUT="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
mkdir -p "$DIR"

GB=$((1024 * 1024 * 1024))
CACHE_LIMIT_GB=10        # free Actions cache allowance per repository
JOB_LIMIT_MIN=360        # GitHub-hosted job limit
ASSET_LIMIT_GB=2         # per-file GitHub Release asset limit

avail_kb() { df -Pk "$1" 2>/dev/null | awk 'NR==2 {print $4}'; }
used_kb() { df -Pk "$1" 2>/dev/null | awk 'NR==2 {print $3}'; }
mnt_present() { mountpoint -q /mnt 2>/dev/null; }
du_bytes() { [[ -e "$1" ]] && du -sb "$1" 2>/dev/null | cut -f1 || echo ""; }
human() { [[ -n "${1:-}" ]] && numfmt --to=iec --suffix=B "$1" || echo "n/a"; }
kb_human() { [[ -n "${1:-}" ]] && numfmt --from-unit=1024 --to=iec --suffix=B "$1" || echo "n/a"; }
mmss() { printf '%dm %02ds' $(($1 / 60)) $(($1 % 60)); }

cmd_mark() {
  local phase="$1" mnt_avail="" mnt_used=""
  if mnt_present; then mnt_avail="$(avail_kb /mnt)"; mnt_used="$(used_kb /mnt)"; fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$phase" "$(date +%s)" \
    "$(avail_kb /)" "$(used_kb /)" "$mnt_avail" "$mnt_used" >> "$MARKS"
}

cmd_sizes() {
  local name path
  : > "$SIZES"
  for entry in "sstate-cache:yocto/sstate-cache" "downloads:yocto/downloads" \
               "tmp:yocto/build/tmp" "deploy:yocto/build/tmp/deploy" \
               "hashserv.db:yocto/build/cache/hashserv.db"; do
    name="${entry%%:*}"; path="${entry#*:}"
    printf '%s\t%s\n' "$name" "$(du_bytes "$path")" >> "$SIZES"
  done
}

size_of() { [[ -f "$SIZES" ]] && awk -F'\t' -v n="$1" '$1 == n {print $2}' "$SIZES"; }

ccache_section() {
  local conf="yocto/build/conf/local.conf" dir=""
  if [[ -f "$conf" ]] && grep -Eq '^[^#]*INHERIT.*\bccache\b' "$conf"; then
    dir="$(ls -d yocto/build/tmp/ccache 2>/dev/null || true)"
  fi
  if [[ -z "$dir" ]]; then
    echo "ccache: not enabled. Yocto's sstate cache already reuses task outputs across runs; ccache would compete for the same 10 GB cache."
    return
  fi
  echo "| ccache | Value |"
  echo "|---|---|"
  echo "| Directory size | $(human "$(du_bytes "$dir")") |"
  if command -v ccache >/dev/null; then
    CCACHE_DIR="$dir" ccache -s 2>/dev/null \
      | awk -F: 'NF==2 {gsub(/^ +| +$/, "", $1); gsub(/^ +| +$/, "", $2); print "| " $1 " | " $2 " |"}'
  fi
}

cmd_report() {
  cmd_mark verify-package-upload
  local flags=() start end prev_t phase t ra ru ma mu
  start="$(awk -F'\t' 'NR==1 {print $2}' "$MARKS")"
  end="$(awk -F'\t' 'END {print $2}' "$MARKS")"
  local elapsed=$((end - start))

  {
    echo "## Runner footprint"
    echo ""
    echo "| Runner | Value |"
    echo "|---|---|"
    echo "| Image | ${ImageOS:-unknown} ${ImageVersion:-} |"
    echo "| CPU cores | $(nproc) |"
    echo "| RAM | $(free -h | awk '/^Mem:/ {print $2}') |"
    echo "| sstate restored from | \`${CACHE_HIT_KEY:-none (cold build)}\` |"
    echo ""

    echo "### Time by phase"
    echo ""
    echo "| Phase | Duration | Share |"
    echo "|---|---:|---:|"
    prev_t=""
    while IFS=$'\t' read -r phase t _; do
      if [[ -n "$prev_t" ]]; then
        local d=$((t - prev_t)) pct=0
        ((elapsed > 0)) && pct=$((100 * d / elapsed))
        echo "| ${phase} | $(mmss "$d") | ${pct}% |"
      fi
      prev_t="$t"
    done < "$MARKS"
    echo "| **Total (after checkout)** | **$(mmss "$elapsed")** | |"
    echo ""

    echo "### Disk"
    echo ""
    if mnt_present; then
      echo "| After phase | / free | / used | /mnt free | /mnt used |"
      echo "|---|---:|---:|---:|---:|"
    else
      echo "| After phase | / free | / used |"
      echo "|---|---:|---:|"
    fi
    local min_free=""
    while IFS=$'\t' read -r phase _ ra ru ma mu; do
      [[ -z "$min_free" || "$ra" -lt "$min_free" ]] && min_free="$ra"
      if mnt_present; then
        echo "| ${phase} | $(kb_human "$ra") | $(kb_human "$ru") | $(kb_human "$ma") | $(kb_human "$mu") |"
      else
        echo "| ${phase} | $(kb_human "$ra") | $(kb_human "$ru") |"
      fi
    done < "$MARKS"
    echo ""

    echo "### Build tree and outputs"
    echo ""
    echo "| Item | Size |"
    echo "|---|---:|"
    for n in sstate-cache downloads tmp deploy hashserv.db; do
      echo "| ${n} (end of bitbake) | $(human "$(size_of "$n")") |"
    done
    local largest_asset=0 artifacts_total=""
    if [[ -d artifacts ]]; then
      artifacts_total="$(du_bytes artifacts)"
      largest_asset="$(find artifacts -type f -printf '%s\n' | sort -n | tail -1)"
      echo "| artifacts/ (uploaded) | $(human "$artifacts_total") |"
      echo "| largest artifact file | $(human "${largest_asset:-0}") |"
    fi
    echo ""

    echo "### ccache"
    echo ""
    ccache_section
    echo ""

    echo "### Free-tier impact"
    echo ""
    local private="unknown" cache_bytes="" cache_count=""
    if [[ -n "${GH_TOKEN:-}" ]]; then
      private="$(gh api "repos/${GITHUB_REPOSITORY}" --jq .private 2>/dev/null)" || private="unknown"
      local usage
      usage="$(gh api "repos/${GITHUB_REPOSITORY}/actions/cache/usage" \
        --jq '"\(.active_caches_size_in_bytes) \(.active_caches_count)"' 2>/dev/null)" || usage=""
      # gh prints the error body on failure; accept only "<bytes> <count>".
      [[ "$usage" =~ ^[0-9]+\ [0-9]+$ ]] && read -r cache_bytes cache_count <<< "$usage"
    fi
    local minutes=$(((elapsed + 59) / 60))
    echo "| Metric | Value |"
    echo "|---|---|"
    echo "| Runner minutes (this job, approx.) | ${minutes} |"
    case "$private" in
      false) echo "| Billable minutes | 0: standard runner on a public repository |" ;;
      true) echo "| Billable minutes | ${minutes} (private repository, counts against the plan quota) |" ;;
      *) echo "| Billable minutes | unknown (repository visibility not readable) |" ;;
    esac
    if [[ -n "$cache_bytes" ]]; then
      echo "| Actions cache in use (repo) | $(human "$cache_bytes") of ${CACHE_LIMIT_GB} GB, ${cache_count} entries |"
    else
      echo "| Actions cache in use (repo) | n/a (needs actions: read) |"
    fi
    echo "| Job time vs ${JOB_LIMIT_MIN} min limit | $((100 * elapsed / 60 / JOB_LIMIT_MIN))% |"
    echo ""

    # Flags: only conditions that need action.
    [[ -z "${CACHE_HIT_KEY:-}" ]] && flags+=("No sstate restored: this was a cold build. Expect about 4 h; keep the nightly running inside the 7-day eviction window.")
    if [[ -n "$cache_bytes" ]] && ((cache_bytes > CACHE_LIMIT_GB * GB * 8 / 10)); then
      flags+=("Actions cache is above 80% of ${CACHE_LIMIT_GB} GB. GitHub evicts least-recently-used entries; lower the sstate budget rather than raising the limit (raising it is billed).")
    fi
    local sstate; sstate="$(size_of sstate-cache)"
    if [[ -n "$sstate" ]] && ((sstate > ${SSTATE_BUDGET_GB:-8} * GB)); then
      flags+=("sstate-cache is $(human "$sstate") before pruning; the save step only keeps entries under the ${SSTATE_BUDGET_GB:-8} GB budget.")
    fi
    if [[ -n "$min_free" ]] && ((min_free < 5 * 1024 * 1024)); then
      flags+=("Lowest free space on / was $(kb_human "$min_free"). Below 5 GB the build risks ENOSPC.")
    fi
    if ((${largest_asset:-0} > ASSET_LIMIT_GB * GB)); then
      flags+=("An artifact file exceeds the ${ASSET_LIMIT_GB} GB GitHub Release asset limit.")
    fi
    if ((elapsed > (JOB_LIMIT_MIN - 60) * 60)); then
      flags+=("Job ran within 60 min of the ${JOB_LIMIT_MIN} min limit.")
    fi
    if ((${#flags[@]} == 0)); then
      echo "No free-tier or capacity flags."
    else
      for f in "${flags[@]}"; do echo "- :warning: ${f}"; done
    fi
  } >> "$OUT"
}

case "${1:-}" in
  mark) cmd_mark "${2:?phase}" ;;
  sizes) cmd_sizes ;;
  report) cmd_report ;;
  *) echo "usage: $0 mark <phase> | sizes | report" >&2 ;;
esac
exit 0

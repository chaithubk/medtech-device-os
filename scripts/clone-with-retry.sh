#!/bin/bash
# clone-with-retry.sh
# Checks out every Yocto layer at the commit pinned in yocto/layers.lock,
# with exponential-backoff retries. Used by local setup (quick-setup.sh) and
# by CI (.github/actions/yocto-setup), so both build from the same revisions.
#
# Usage:
#   bash scripts/clone-with-retry.sh            # fetch or verify all layers
#   bash scripts/clone-with-retry.sh --check    # validate layers.lock only
#
# Idempotent: a layer already at its pinned commit is skipped. A layer at a
# different commit is moved to the pinned one unless it has local changes.

set -euo pipefail

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
YOCTO_DIR="$PROJECT_ROOT/yocto"
LOCK_FILE="${LAYERS_LOCK:-$YOCTO_DIR/layers.lock}"

MAX_RETRIES=3
INITIAL_DELAY=5
BACKOFF_MULTIPLIER=2

export GIT_TERMINAL_PROMPT=0
GIT_NET=(-c http.lowSpeedLimit=1000 -c http.lowSpeedTime=30)

read_lock() {
    # Prints "name url branch commit" for every non-comment line.
    grep -vE '^[[:space:]]*(#|$)' "$LOCK_FILE"
}

check_lock() {
    local errors=0 name url branch commit extra
    [ -f "$LOCK_FILE" ] || { echo "FAIL: $LOCK_FILE not found"; return 1; }
    while read -r name url branch commit extra; do
        if [ -z "$commit" ] || [ -n "${extra:-}" ]; then
            echo "FAIL: malformed line for '${name}': expected 'name url branch commit'"
            errors=$((errors + 1)); continue
        fi
        if ! [[ "$commit" =~ ^[0-9a-f]{40}$ ]]; then
            echo "FAIL: ${name}: commit must be a full 40-character SHA, got '${commit}'"
            errors=$((errors + 1))
        fi
        if ! [[ "$url" =~ ^https:// ]]; then
            echo "FAIL: ${name}: url must be https, got '${url}'"
            errors=$((errors + 1))
        fi
    done < <(read_lock)
    [ "$errors" -eq 0 ] && echo "OK: $LOCK_FILE is well-formed ($(read_lock | wc -l) layers)"
    return "$errors"
}

retry() {
    local attempt=1 delay=$INITIAL_DELAY
    while true; do
        if "$@"; then return 0; fi
        if [ "$attempt" -ge "$MAX_RETRIES" ]; then return 1; fi
        echo "   WARNING: attempt $attempt failed; retrying in ${delay}s..."
        sleep "$delay"
        attempt=$((attempt + 1)); delay=$((delay * BACKOFF_MULTIPLIER))
    done
}

fetch_pinned() {
    local target="$1" url="$2" branch="$3" commit="$4"
    # Fetch the exact commit; fall back to the branch tip plus history if the
    # server does not allow fetching by SHA.
    if git "${GIT_NET[@]}" -C "$target" fetch -q --depth 1 origin "$commit" 2>/dev/null; then
        return 0
    fi
    git "${GIT_NET[@]}" -C "$target" fetch -q --depth 500 origin "refs/heads/${branch}:refs/remotes/origin/${branch}"
    git -C "$target" cat-file -e "${commit}^{commit}"
}

checkout_layer() {
    local name="$1" url="$2" branch="$3" commit="$4"
    local target="$YOCTO_DIR/$name"

    if [ -d "$target/.git" ]; then
        local head
        head="$(git -C "$target" rev-parse HEAD 2>/dev/null || true)"
        if [ "$head" = "$commit" ]; then
            echo "   SKIP: $name already at ${commit:0:12}"
            return 0
        fi
        if [ -n "$(git -C "$target" status --porcelain --untracked-files=no)" ]; then
            echo "   FAIL: $name has local changes and is at ${head:0:12}, not the pinned ${commit:0:12}"
            return 1
        fi
        echo "   MOVE: $name ${head:0:12} -> ${commit:0:12}"
    else
        echo "   FETCH: $name @ ${commit:0:12} ($branch) from $url"
        git init -q "$target"
        git -C "$target" remote add origin "$url"
    fi

    retry fetch_pinned "$target" "$url" "$branch" "$commit" || {
        echo "   FAIL: could not fetch $name @ $commit"
        return 1
    }
    git -C "$target" -c advice.detachedHead=false checkout -q --detach "$commit"
    [ "$(git -C "$target" rev-parse HEAD)" = "$commit" ] || {
        echo "   FAIL: $name is not at the pinned commit after checkout"
        return 1
    }
    echo "   OK: $name @ ${commit:0:12}"
}

check_lock
[ "${1:-}" = "--check" ] && exit 0

echo "=== Checking out pinned Yocto layers ==="
mkdir -p "$YOCTO_DIR"
while read -r name url branch commit; do
    checkout_layer "$name" "$url" "$branch" "$commit" </dev/null
done < <(read_lock)

if [ ! -d "$YOCTO_DIR/meta-medtech" ]; then
    echo "   FAIL: meta-medtech not found at $YOCTO_DIR/meta-medtech"
    exit 1
fi
echo "   OK: meta-medtech present in the workspace checkout"
echo "OK: all layers at their pinned commits"

#!/usr/bin/env bash
# Build the BusyBox the image ships: same version and the poky defconfig at the
# revision pinned in yocto/layers.lock. Shell scripts that run on the device are
# tested against this build, since distro BusyBox (Debian, Alpine, Docker) enables
# options the image lacks (head -c, od -A, base64, install, ...).
#
# Usage: scripts/build-image-busybox.sh [OUTDIR]   -> prints OUTDIR/busybox
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/medtech-image-busybox}"
VERSION="1.36.1"                      # poky scarthgap meta/recipes-core/busybox/busybox_1.36.1.bb
SHA256="b8cc24c9574d809e7279c3be349795c5d5ceb6fdf19ca709f80cde50e47de314"
REV="$(awk '$1=="poky"{print $4}' "$REPO/yocto/layers.lock")"
[[ -n "$REV" ]] || { echo "poky revision not found in yocto/layers.lock" >&2; exit 1; }

if [[ -x "$OUT/busybox" ]]; then echo "$OUT/busybox"; exit 0; fi
mkdir -p "$OUT"
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

curl -fsSL "https://raw.githubusercontent.com/yoctoproject/poky/$REV/meta/recipes-core/busybox/busybox/defconfig" -o "$WORK/defconfig"
for url in "https://busybox.net/downloads/busybox-$VERSION.tar.bz2" \
           "https://archive.ubuntu.com/ubuntu/pool/main/b/busybox/busybox_$VERSION.orig.tar.bz2"; do
  curl -fsSL "$url" -o "$WORK/bb.tar.bz2" && break || true
done
echo "$SHA256  $WORK/bb.tar.bz2" | sha256sum -c - >&2
tar -xjf "$WORK/bb.tar.bz2" -C "$WORK"

cd "$WORK/busybox-$VERSION"
cp "$WORK/defconfig" .config
yes '' | make oldconfig >/dev/null 2>&1 || true
sed -i 's/^# CONFIG_STATIC is not set/CONFIG_STATIC=y/' .config
yes '' | make oldconfig >/dev/null 2>&1 || true
make -j"$(nproc)" >"$WORK/build.log" 2>&1 || { tail -20 "$WORK/build.log" >&2; exit 1; }
install -m 0755 busybox "$OUT/busybox"
echo "$OUT/busybox"

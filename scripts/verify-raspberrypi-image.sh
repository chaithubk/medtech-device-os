#!/usr/bin/env bash
# Check the contents of a Raspberry Pi 4 SD card image without a board.
#
# Usage: verify-raspberrypi-image.sh <image.wic.gz> <expected BUILD_ID> [expected IMAGE_VERSION]
# Needs sfdisk, debugfs and mtools. It cannot show that the image boots.
set -euo pipefail

IMAGE="${1:?usage: $0 <image.wic.gz> <build id> [image version]}"
BUILD_ID="${2:?expected BUILD_ID}"
VERSION="${3:-}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
FAILED=0
check() {  # check <description> <command...>
  local what="$1"; shift
  if "$@" > /dev/null 2>&1; then echo "  OK    $what"; else echo "::error::$what"; FAILED=1; fi
}

gzip -dc "$IMAGE" > "$WORK/disk.img"
mapfile -t PARTS < <(sfdisk -J "$WORK/disk.img" \
  | python3 -c 'import json,sys; [print(p["start"], p["size"]) for p in json.load(sys.stdin)["partitiontable"]["partitions"]]')
[[ ${#PARTS[@]} -eq 2 ]] || { echo "::error::Expected 2 partitions, found ${#PARTS[@]}"; exit 1; }
for i in 0 1; do
  read -r start size <<< "${PARTS[$i]}"
  dd if="$WORK/disk.img" of="$WORK/p$((i + 1)).img" bs=1M iflag=skip_bytes,count_bytes \
    skip=$((start * 512)) count=$((size * 512)) conv=sparse status=none
done

# Read each file fully before matching: "cmd | grep -q" can fail under pipefail.
boot_file() { mtype -i "$WORK/p1.img" "::$1" | tr -d '\r'; }
root_file() { debugfs -R "cat $1" "$WORK/p2.img" 2>/dev/null; }
root_has() { grep -q '^Inode:' <<< "$(debugfs -R "stat $1" "$WORK/p2.img" 2>/dev/null)"; }
boot_has_line() { grep -Eq "$2" <<< "$(boot_file "$1")"; }
root_has_line() { grep -Eq "$2" <<< "$(root_file "$1")"; }

echo "Boot partition"
for f in start4.elf fixup4.dat kernel8.img bcm2711-rpi-4-b.dtb config.txt cmdline.txt LICENCE.broadcom; do
  check "$f present" mdir -b -i "$WORK/p1.img" "::$f"
done
check "serial console enabled" boot_has_line config.txt '^enable_uart=1$'
check "kernel uses the second SD card partition as root" boot_has_line cmdline.txt 'root=/dev/mmcblk0p2( |$)'

echo "Root filesystem"
check "BUILD_ID is ${BUILD_ID}" root_has_line /usr/lib/os-release "^BUILD_ID=\"?${BUILD_ID}\"?$"
if [[ -n "$VERSION" ]]; then
  check "IMAGE_VERSION is ${VERSION}" root_has_line /usr/lib/os-release "^IMAGE_VERSION=\"?${VERSION//./\\.}\"?$"
fi
check "SSH key wizard uses ttyS0" root_has_line /usr/lib/systemd/system/firstboot-ssh-setup.service '^TTYPath=/dev/ttyS0$'
MODEL="$(root_file /etc/medtech/edge-analytics.env | sed -n 's/^MODEL_PATH=//p')"
check "sepsis model present at ${MODEL:-<MODEL_PATH unset>}" root_has "${MODEL:-/unset}"
check "root password locked" root_has_line /etc/shadow '^root:[!*]'
if root_has /home/medadmin/.ssh/authorized_keys; then
  echo "::error::An SSH key is baked into the image"; FAILED=1
else
  echo "  OK    no SSH key baked in"
fi
check "licence texts present" root_has /usr/share/common-licenses/license.manifest

exit "$FAILED"

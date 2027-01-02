#!/bin/bash
# Boot MedTech Device OS image in QEMU ARM64 emulator
# Usage: bash scripts/run-qemu.sh [--graphics]
#        (default: nographic mode; use --graphics for GUI)

set -euo pipefail

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
YOCTO_ROOT="$PROJECT_ROOT/yocto"
BUILD_DIR="$YOCTO_ROOT/build"
DEPLOY_DIR="$BUILD_DIR/tmp/deploy/images/qemuarm64"
EXTRACTED_IMAGE_DIR="$PROJECT_ROOT/qemu-release/extracted/payload/image"
ARTIFACTS_DIR="$PROJECT_ROOT/artifacts"

echo "=== MedTech Device OS - QEMU Runner ==="

# Empty: boot core-image-medtech-dev when it is built, else core-image-medtech.
IMAGE_NAME=""
GRAPHICS="-nographic"
DRY_RUN=0
SSH_PORT=""
# Guest RAM in MB; override with QEMU_MEMORY_MB (the CI E2E smoke uses 1024).
# Host port for the clinician dashboard (guest :8080); override with MEDTECH_UI_HOST_PORT.

while [[ $# -gt 0 ]]; do
    case "$1" in
        --graphics)
            GRAPHICS="-display gtk"
            shift
            ;;
        --image-name)
            IMAGE_NAME="${2:-}"
            shift 2
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        --ssh-port)
            SSH_PORT="${2:-}"
            [ -n "$SSH_PORT" ] || { echo "❌ --ssh-port needs a port"; exit 2; }
            shift 2
            ;;
        -h|--help)
            echo "Usage: bash scripts/run-qemu.sh [--graphics] [--image-name <pn>] [--ssh-port <port>] [--dry-run]"
            exit 0
            ;;
        *)
            echo "Unknown argument: $1"
            exit 2
            ;;
    esac
done

# Check for required binaries
if ! command -v qemu-system-aarch64 &> /dev/null; then
    echo "❌ qemu-system-aarch64 not found"
    exit 1
fi

log() { echo "⚠️  $*"; }
die() { echo "❌ $*" >&2; exit 1; }

# Bind the port the way the real launch does. Under WSL2 a port can be held outside
# the distribution, where ss and lsof do not see it.
port_is_free() {
    local out
    out="$(echo quit | qemu-system-aarch64 -machine none -nodefaults -display none -monitor stdio \
        -netdev "user,id=probe,hostfwd=tcp:127.0.0.1:$1-:1" 2>&1)" || true
    [[ "$out" != *"host forwarding rule"* ]]
}

# pick_port <name> <port> <non-empty if the user chose it> <how to choose another>
# Prints the port to use. A default port falls back to the next free one of ten; a
# port the user chose is used or refused.
pick_port() {
    local name="$1" port="$2" chosen="$3" hint="$4" candidate
    [[ "$port" =~ ^[1-9][0-9]{0,4}$ ]] && (( port <= 65535 )) || die "Invalid $name port: $port"
    if port_is_free "$port"; then
        echo "$port"
        return
    fi
    [[ -z "$chosen" ]] || die "Host port $port ($name) is already in use. Choose another with $hint"
    for (( candidate = port + 1; candidate <= port + 10; candidate++ )); do
        if port_is_free "$candidate"; then
            log "Host port $port ($name) is already in use; using $candidate instead" >&2
            echo "$candidate"
            return
        fi
    done
    die "Host ports $port-$((port + 10)) ($name) are all in use. Choose another with $hint"
}

SSH_PORT="$(pick_port SSH "${SSH_PORT:-2222}" "${SSH_PORT:+1}" "--ssh-port <port>")"
UI_PORT="$(pick_port dashboard "${MEDTECH_UI_HOST_PORT:-8080}" "${MEDTECH_UI_HOST_PORT:+1}" "MEDTECH_UI_HOST_PORT=<port>")"

pick_latest_in_dir() {
    local dir="$1"
    local pattern="$2"

    find -L "$dir" -maxdepth 1 \( -type f -o -type l \) -name "$pattern" -printf '%T@ %p\n' 2>/dev/null \
        | sort -nr \
        | head -n 1 \
        | cut -d' ' -f2-
}

pick_latest() {
    local pattern="$1"

    pick_latest_in_dir "$IMAGE_DIR" "$pattern"
}

extract_bundle_if_needed() {
    local bundle=""

    if [ -d "$EXTRACTED_IMAGE_DIR" ]; then
        if [ -n "$(pick_latest_in_dir "$EXTRACTED_IMAGE_DIR" 'Image*' || true)" ] && [ -n "$(pick_latest_in_dir "$EXTRACTED_IMAGE_DIR" '*.ext4' || true)" ]; then
            return 0
        fi
    fi

    bundle="$(find "$ARTIFACTS_DIR" -maxdepth 1 -type f -name '*qemuarm64-bundle.tar.gz' | head -n 1 2>/dev/null || true)"
    if [ -z "$bundle" ]; then
        return 1
    fi

    echo "Extracted artifact payload missing or incomplete."
    echo "Extracting bundle: $bundle"
    mkdir -p "$PROJECT_ROOT/qemu-release/extracted"
    tar -xzf "$bundle" -C "$PROJECT_ROOT/qemu-release/extracted"
}

resolve_image_dir() {
    if [ -d "$DEPLOY_DIR" ]; then
        if [ -n "$(pick_latest_in_dir "$DEPLOY_DIR" 'Image*' || true)" ] && [ -n "$(pick_latest_in_dir "$DEPLOY_DIR" '*.ext4' || true)" ]; then
            IMAGE_DIR="$DEPLOY_DIR"
            IMAGE_SOURCE="local build output"
            return 0
        fi
    fi

    if [ -d "$EXTRACTED_IMAGE_DIR" ]; then
        if [ -n "$(pick_latest_in_dir "$EXTRACTED_IMAGE_DIR" 'Image*' || true)" ] && [ -n "$(pick_latest_in_dir "$EXTRACTED_IMAGE_DIR" '*.ext4' || true)" ]; then
            IMAGE_DIR="$EXTRACTED_IMAGE_DIR"
            IMAGE_SOURCE="extracted artifact payload"
            return 0
        fi
    fi

    if extract_bundle_if_needed; then
        if [ -n "$(pick_latest_in_dir "$EXTRACTED_IMAGE_DIR" 'Image*' || true)" ] && [ -n "$(pick_latest_in_dir "$EXTRACTED_IMAGE_DIR" '*.ext4' || true)" ]; then
            IMAGE_DIR="$EXTRACTED_IMAGE_DIR"
            IMAGE_SOURCE="artifact bundle (auto-extracted)"
            return 0
        fi
    fi

    return 1
}

IMAGE_DIR=""
IMAGE_SOURCE=""

if ! resolve_image_dir; then
    echo "❌ No bootable image source found"
    echo "Checked local build output: $DEPLOY_DIR"
    echo "Checked extracted artifacts: $EXTRACTED_IMAGE_DIR"
    echo "Checked bundle tarball in: $ARTIFACTS_DIR"
    echo "Try: bash scripts/download-and-run-qemu.sh"
    exit 1
fi

echo "Image source: $IMAGE_SOURCE"
echo "Image dir   : $IMAGE_DIR"

KERNEL="$IMAGE_DIR/Image-qemuarm64.bin"
if [[ ! -e "$KERNEL" ]]; then
    KERNEL="$(pick_latest 'Image*qemuarm64*.bin')"
fi
if [[ -z "$KERNEL" ]]; then
    KERNEL="$(pick_latest 'Image')"
fi
if [[ -z "$KERNEL" ]]; then
    KERNEL="$(pick_latest 'Image*')"
fi

if [[ -z "$IMAGE_NAME" ]]; then
    if compgen -G "$IMAGE_DIR/core-image-medtech-dev-qemuarm64*.ext4" > /dev/null; then
        IMAGE_NAME="core-image-medtech-dev"
    else
        IMAGE_NAME="core-image-medtech"
    fi
fi
echo "Image name  : $IMAGE_NAME"
if [[ "$IMAGE_NAME" == *-dev ]]; then
    echo "              dev image: root, no password, on the console and ssh -p ${SSH_PORT} root@127.0.0.1"
fi

ROOTFS="$IMAGE_DIR/${IMAGE_NAME}-qemuarm64.rootfs.ext4"
if [[ ! -e "$ROOTFS" ]]; then
    ROOTFS="$(pick_latest "${IMAGE_NAME}-qemuarm64*.rootfs.ext4")"
fi
if [[ -z "$ROOTFS" ]]; then
    ROOTFS="$(pick_latest "${IMAGE_NAME}-qemuarm64*.ext4")"
fi
if [[ -z "$ROOTFS" ]]; then
    ROOTFS="$(pick_latest '*.ext4')"
fi

if [ -n "$ROOTFS" ] && [[ "$ROOTFS" == *.wic* ]]; then
    echo "❌ Found disk image but not ext4 rootfs: $ROOTFS"
    echo "This runner expects an ext4 image for -drive format=raw."
    exit 1
fi

if [ -n "$ROOTFS" ] && [ ! -f "$ROOTFS" ]; then
    ROOTFS=""
fi

if [ -z "$ROOTFS" ] && [ "$IMAGE_DIR" = "$EXTRACTED_IMAGE_DIR" ]; then
    echo "❌ No ext4 rootfs found in extracted payload image directory: $EXTRACTED_IMAGE_DIR"
    echo "Re-extract the bundle or use: bash scripts/download-and-run-qemu.sh"
    exit 1
fi

if [ -z "$ROOTFS" ]; then
    ROOTFS="$(pick_latest "${IMAGE_NAME}-qemuarm64*.ext4")"
fi

if [ -z "$KERNEL" ] || [ ! -f "$KERNEL" ]; then
    echo "❌ Kernel not found: $KERNEL"
    echo "Build the image first: bitbake core-image-medtech"
    echo "Or download/extract release bundle via: bash scripts/download-and-run-qemu.sh"
    exit 1
fi

if [ -z "$ROOTFS" ] || [ ! -f "$ROOTFS" ]; then
    echo "❌ Rootfs not found: $ROOTFS"
    echo "Build the image first: bitbake core-image-medtech"
    echo "Or download/extract release bundle via: bash scripts/download-and-run-qemu.sh"
    exit 1
fi

echo "Kernel : $KERNEL"
echo "Rootfs : $ROOTFS"
echo "Graphics: ${GRAPHICS// /}"
echo ""
echo "╔════════════════════════════════════════════════════════════════════╗"
echo "║                   MedTech Device OS - First Boot                   ║"
echo "╚════════════════════════════════════════════════════════════════════╝"
echo ""
echo "On first boot, an interactive SSH key provisioning wizard opens on ttyAMA0."
echo "No default medadmin password is enabled in the image."
echo ""
echo "Provide your SSH public key when prompted to enable SSH access."
echo "After provisioning, password login is permanently disabled."
echo ""
echo "See: docs/guides/first-boot-setup.md for complete instructions."
echo ""
echo "Once SSH key is provisioned, connect from host:"
echo "  ssh -i ~/.ssh/id_medtech -p ${SSH_PORT} medadmin@localhost"
echo "Clinician dashboard (after boot): http://localhost:${UI_PORT}/"
echo ""
echo "To quit QEMU: Ctrl+A then X (or: shutdown -h now)"
echo ""

if [[ "$DRY_RUN" -eq 1 ]]; then
    echo "Dry run enabled."
    exit 0
fi

# Boot QEMU with ARM64 VM configuration
exec qemu-system-aarch64 \
    -machine virt \
    -cpu cortex-a57 \
    -smp 4 \
    -m "${QEMU_MEMORY_MB:-256}" \
    -kernel "$KERNEL" \
    -drive id=disk0,file="$ROOTFS",if=none,format=raw \
    -device virtio-blk-pci,drive=disk0,romfile= \
    -device virtio-net-pci,netdev=net0,mac=52:54:00:12:34:02,romfile= \
    -netdev user,id=net0,hostfwd=tcp:127.0.0.1:${SSH_PORT}-:22,hostfwd=tcp:127.0.0.1:${UI_PORT}-:8080 \
    -device qemu-xhci \
    -device usb-tablet \
    -device usb-kbd \
    -device virtio-gpu-pci \
    -object rng-random,filename=/dev/urandom,id=rng0 \
    -device virtio-rng-pci,rng=rng0 \
    $GRAPHICS \
    -append "root=/dev/vda rw console=ttyAMA0,115200"


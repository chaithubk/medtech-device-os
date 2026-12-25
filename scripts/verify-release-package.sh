#!/usr/bin/env bash
# Verify the integrity of a packaged release bundle.
# Checks SHA256 checksums, archive structure, and required payload files.

set -euo pipefail

usage() {
  cat <<'EOF'
Usage:
  bash scripts/verify-release-package.sh --image-name <pn> [options]

Options:
  --image-name <pn>   BitBake image recipe name, for example core-image-medtech.
  --machine <name>    Yocto machine name. Default: qemuarm64.
  --output-dir <dir>  Package output directory. Default: ./artifacts.
  -h, --help          Show this help.
EOF
}

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

IMAGE_NAME=""
MACHINE="qemuarm64"
OUTPUT_DIR="$PROJECT_ROOT/artifacts"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --image-name)
      IMAGE_NAME="${2:-}"
      shift 2
      ;;
    --machine)
      MACHINE="${2:-}"
      shift 2
      ;;
    --output-dir)
      OUTPUT_DIR="${2:-}"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -z "$IMAGE_NAME" ]]; then
  echo "Error: --image-name is required." >&2
  usage >&2
  exit 2
fi

ARCHIVE_PATH="$OUTPUT_DIR/${IMAGE_NAME}-${MACHINE}-bundle.tar.gz"
MANIFEST_PATH="$OUTPUT_DIR/${IMAGE_NAME}-${MACHINE}-manifest.json"
CHECKSUMS_PATH="$OUTPUT_DIR/SHA256SUMS"

for required_file in "$ARCHIVE_PATH" "$MANIFEST_PATH" "$CHECKSUMS_PATH"; do
  if [[ ! -f "$required_file" ]]; then
    echo "Error: required package file missing: $required_file" >&2
    exit 1
  fi
done

(
  cd "$OUTPUT_DIR"
  sha256sum -c "$(basename "$CHECKSUMS_PATH")"
)

if ! python3 -m json.tool "$MANIFEST_PATH" > /dev/null; then
  echo "Error: package manifest is not valid JSON: $MANIFEST_PATH" >&2
  exit 1
fi

ARCHIVE_LISTING="$(mktemp)"
trap 'rm -f "$ARCHIVE_LISTING"' EXIT
tar -tzf "$ARCHIVE_PATH" > "$ARCHIVE_LISTING"

if ! grep -Eq '^payload/image/.+\.ext4$' "$ARCHIVE_LISTING"; then
  echo "Error: archive does not contain a rootfs ext4 payload." >&2
  exit 1
fi

if ! grep -Eq '^payload/metadata/manifest\.json$' "$ARCHIVE_LISTING"; then
  echo "Error: archive does not contain the package manifest." >&2
  exit 1
fi

# Dev-only content must never ship. Reject a bundle that carries the dev image's
# packages or lacks the first-boot key wizard the dev image drops.
if [[ "$IMAGE_NAME" == *-dev ]]; then
  echo "Error: refusing to verify a development image as a release: $IMAGE_NAME" >&2
  exit 1
fi
ROOTFS_MANIFEST="$(grep -E '^payload/metadata/.+\.rootfs\.manifest$' "$ARCHIVE_LISTING" | head -n1 || true)"
if [[ -z "$ROOTFS_MANIFEST" ]]; then
  echo "Error: archive does not contain the rootfs package manifest." >&2
  exit 1
fi
DEV_ONLY_PACKAGES_RE='^(mosquitto-clients|systemd-analyze|gdb|gdbserver|strace) '
# Read once into a variable: "tar | grep -q" fails under pipefail when grep finds its
# match and exits before tar has finished writing.
ROOTFS_PKGS="$(tar -xzOf "$ARCHIVE_PATH" "$ROOTFS_MANIFEST")"
DEV_LEAKS="$(grep -E "$DEV_ONLY_PACKAGES_RE" <<< "$ROOTFS_PKGS" || true)"
if ! grep -Eq '^firstboot-ssh-setup ' <<< "$ROOTFS_PKGS"; then
  DEV_LEAKS="${DEV_LEAKS:+$DEV_LEAKS
}firstboot-ssh-setup missing (dev image access policy)"
fi
if [[ -n "$DEV_LEAKS" ]]; then
  echo "Error: release rootfs contains development-only packages:" >&2
  echo "$DEV_LEAKS" | sed 's#^#  #' >&2
  exit 1
fi

# ML runtime is LiteRT only (docs/adr/ADR-007-litert-device-runtime.md).
if ! grep -Eq '^python3-ai-edge-litert ' <<< "$ROOTFS_PKGS"; then
  echo "Error: release rootfs does not contain the LiteRT runtime (python3-ai-edge-litert)." >&2
  exit 1
fi
TF_LEAKS="$(grep -E '^(tensorflow-lite|python3-tensorflow-lite|python3-tensorflow|tensorflow) ' <<< "$ROOTFS_PKGS" || true)"
if [[ -n "$TF_LEAKS" ]]; then
  echo "Error: release rootfs contains TensorFlow packages; LiteRT replaces them (ADR-007):" >&2
  echo "$TF_LEAKS" | sed 's#^#  #' >&2
  exit 1
fi

echo "=== Release bundle verification passed ==="
echo "Archive: $ARCHIVE_PATH"
echo "Contents summary:"
grep -E '^payload/(image|metadata|sbom)/' "$ARCHIVE_LISTING" | sed 's#^#  #' || true
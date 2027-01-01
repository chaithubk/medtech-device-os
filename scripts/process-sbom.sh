#!/bin/bash
# process-sbom.sh
# Collects the Yocto-native SPDX outputs produced by the create-spdx bbclass
# and copies them into the top-level sbom/ directory for CI artifact upload.
#
# Prerequisites: a successful `bitbake core-image-medtech` run.
# Standards:     SPDX 2.2 / ISO/IEC 5962:2021, NTIA Minimum Elements

set -e

SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
BUILD_DIR="$PROJECT_ROOT/yocto/build"
MACHINE="${MACHINE:-qemuarm64}"
# Only this image's SBOM is collected. A job that also builds core-image-medtech-dev
# leaves its SBOM in the same deploy directory; it must not end up in the artifact.
IMAGE="${IMAGE:-core-image-medtech}"
IMG_DIR="$BUILD_DIR/tmp/deploy/images/$MACHINE"
OUTPUT_DIR="$PROJECT_ROOT/sbom"

echo "=== Processing Yocto SPDX SBOM ==="
echo ""

if [ ! -d "$IMG_DIR" ]; then
    echo "ERROR: image deploy directory not found: $IMG_DIR" >&2
    exit 1
fi

mkdir -p "$OUTPUT_DIR"
echo "Image  : $IMAGE"
echo "Source : $IMG_DIR"
echo "Output : $OUTPUT_DIR"
echo ""

# create-spdx (SPDX 2.2 on kirkstone and scarthgap) writes the image SBOM next to the image:
#   <IMAGE_NAME>.spdx.tar.zst    (index + per-recipe/package SPDX 2.2 documents)
#   <IMAGE_NAME>.spdx.index.json (when present)
# <IMAGE_LINK_NAME>.spdx.* are symlinks to the same files; copy regular files only.
# IMAGE_NAME starts with "<image>-<machine>.", so core-image-medtech-dev-<machine>.* is
# not matched when IMAGE is core-image-medtech.
IMG_COUNT=0
while IFS= read -r -d '' f; do
    cp "$f" "$OUTPUT_DIR/"
    IMG_COUNT=$((IMG_COUNT + 1))
done < <(find "$IMG_DIR" -maxdepth 1 -type f -name "${IMAGE}-${MACHINE}.*" \( -name "*.spdx.tar.zst" -o -name "*.spdx.index.json" -o -name "*.spdx.json" \) -print0)
[ "$IMG_COUNT" -gt 0 ] && echo "  Image SBOM : $IMG_COUNT file(s) copied"

# Exactly one image SBOM archive, or the build stops here with the reason. Zero means
# IMAGE or MACHINE does not match what bitbake built (for example after a rename);
# more than one means IMAGE_NAME no longer tells two images apart.
ARCHIVES=$(find "$IMG_DIR" -maxdepth 1 -type f -name "${IMAGE}-${MACHINE}.*.spdx.tar.zst" | wc -l)
if [ "$ARCHIVES" -ne 1 ]; then
    echo "ERROR: expected one SPDX archive for ${IMAGE} on ${MACHINE} in $IMG_DIR, found ${ARCHIVES}" >&2
    find "$IMG_DIR" -maxdepth 1 -name '*.spdx.tar.zst' -printf '  %f\n' >&2
    exit 1
fi

# Legacy layout: an spdx/ subdirectory under the image deploy dir.
JSON_COUNT=0
RDF_COUNT=0
ARC_COUNT=0
SPDX_DIR="$IMG_DIR/spdx"
if [ -d "$SPDX_DIR" ]; then
    while IFS= read -r -d '' f; do
        cp "$f" "$OUTPUT_DIR/"
        JSON_COUNT=$((JSON_COUNT + 1))
    done < <(find "$SPDX_DIR" -maxdepth 2 -name "*.json" -type f -print0)
    while IFS= read -r -d '' f; do
        cp "$f" "$OUTPUT_DIR/"
        RDF_COUNT=$((RDF_COUNT + 1))
    done < <(find "$SPDX_DIR" -maxdepth 2 \( -name "*.rdf" -o -name "*.rdf.gz" \) -type f -print0)
    while IFS= read -r -d '' f; do
        cp "$f" "$OUTPUT_DIR/"
        ARC_COUNT=$((ARC_COUNT + 1))
    done < <(find "$SPDX_DIR" -maxdepth 2 \( -name "*.tar.gz" -o -name "*.tgz" -o -name "*.tar.zst" \) -type f -print0)
    LEGACY=$((JSON_COUNT + RDF_COUNT + ARC_COUNT))
    [ "$LEGACY" -gt 0 ] && echo "  Legacy spdx/: $LEGACY file(s) copied"
fi

# ── Summary ───────────────────────────────────────────────────────────────────
TOTAL=$((IMG_COUNT + JSON_COUNT + RDF_COUNT + ARC_COUNT))
if [ "$TOTAL" -eq 0 ]; then
    echo "WARNING: No SPDX files found under $IMG_DIR"
    echo "Ensure INHERIT += \"create-spdx\" is set in local.conf."
    exit 0
fi

echo ""
echo "=== SPDX SBOM ready ($TOTAL file(s)) ==="
echo ""
ls -lh "$OUTPUT_DIR/"
echo ""
echo "Formats and references:"
echo "  SPDX 2.2  / ISO/IEC 5962:2021"
echo "  NTIA Minimum Elements"
echo ""
echo "Compatible tooling:"
echo "  OWASP Dependency-Check  --  anchore-cli  --  spdx-tools  --  trivy"

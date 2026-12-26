#!/usr/bin/env bash
# Decide the Yocto CI tier from a list of changed files (one path per line on stdin).
#
# Prints one line for $GITHUB_OUTPUT:
#   mode=none    no Yocto-affecting change
#                (also: only Raspberry Pi files, which the QEMU image does not use)
#   mode=image   anything under yocto/ except Markdown (recipes, SRCREV and PV pins,
#                contract pins, installed files, conf, classes), the QEMU E2E harness
#                (scripts/e2e-qemu.sh, tests/e2e/), or the image build definition
#                (build-image.yml, yocto-* and package-verify-bundle actions).
#                Builds the full image and boots it in QEMU, because a recipe that
#                passes do_package_qa can still fail to start on the target. The
#                read-only sstate cache keeps a recipe-only PR close to a no-op rebuild.
set -euo pipefail

mode="none"

while IFS= read -r path; do
  [[ -z "$path" ]] && continue
  case "$path" in
    yocto/layers-raspberrypi.lock|yocto/conf/raspberrypi*|yocto/meta-medtech/conf/machine/*|yocto/meta-medtech/dynamic-layers/raspberrypi/*)
      continue ;;
  esac
  if [[ "$path" == scripts/e2e-qemu.sh || "$path" == tests/e2e/* \
     || "$path" == .github/workflows/build-image.yml \
     || "$path" == .github/actions/yocto-* || "$path" == .github/actions/package-verify-bundle/* ]]; then
    mode="image"
  elif [[ "$path" == yocto/* && "$path" != *.md ]]; then
    mode="image"
  fi
done

echo "mode=${mode}"

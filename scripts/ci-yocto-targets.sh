#!/usr/bin/env bash
# Decide the Yocto CI tier from a list of changed files (one path per line on stdin).
#
# Prints two lines for $GITHUB_OUTPUT:
#   mode=none     no Yocto-affecting change
#   mode=recipes  only recipe files (.bb, .bbappend) under yocto/meta-medtech/recipes-*/<dir>/
#                 changed; targets=<space-separated PNs> are checked up to do_package_qa
#   mode=image    anything else under yocto/ (conf, classes, layer.conf, image recipes, ...),
#                 including files a recipe installs (recipes-*/<dir>/files/: systemd units,
#                 env files, broker and sshd config), which change runtime behaviour that
#                 only a booted image can prove,
#                 or the QEMU E2E harness (scripts/e2e-qemu.sh, tests/e2e/), or the image
#                 build definition (build-image.yml, yocto-* and package-verify-bundle actions)
#                 needs the full image build
set -euo pipefail

LAYER="yocto/meta-medtech"
mode="none"
declare -A targets=()

pn_from_file() {
  local base="${1##*/}"
  base="${base%.bbappend}"
  base="${base%.bb}"
  # Strip a trailing _<version> (digits, %, git) to get PN.
  echo "$base" | sed -E 's/_([0-9%]|git).*$//'
}

while IFS= read -r path; do
  [[ -z "$path" ]] && continue
  # The QEMU E2E harness and the image build definition can only be proven
  # against a full image.
  if [[ "$path" == scripts/e2e-qemu.sh || "$path" == tests/e2e/* \
     || "$path" == .github/workflows/build-image.yml \
     || "$path" == .github/actions/yocto-* || "$path" == .github/actions/package-verify-bundle/* ]]; then
    mode="image"
    continue
  fi
  [[ "$path" == yocto/* ]] || continue
  [[ "$path" == *.md ]] && continue

  if [[ "$path" =~ ^${LAYER}/recipes-[^/]+/[^/]+/files/ ]]; then
    # Installed payload (units, env, config): boot the image to prove it.
    mode="image"
  elif [[ "$path" =~ ^${LAYER}/recipes-[^/]+/([^/]+)/ ]]; then
    recipe_dir="$(echo "$path" | cut -d/ -f1-4)"
    found=0
    while IFS= read -r f; do
      found=1
      pn="$(pn_from_file "$f")"
      if [[ "$pn" == core-image-* ]]; then
        mode="image"
      else
        targets["$pn"]=1
      fi
    done < <(find "$recipe_dir" -maxdepth 1 \( -name '*.bb' -o -name '*.bbappend' \) 2>/dev/null | sort)
    if (( found == 0 )); then
      mode="image"
    fi
    [[ "$mode" == "none" ]] && mode="recipes"
  else
    mode="image"
  fi
done

if [[ "$mode" == "image" ]]; then
  echo "mode=image"
  echo "targets="
elif [[ "$mode" == "recipes" && ${#targets[@]} -gt 0 ]]; then
  echo "mode=recipes"
  echo "targets=$(printf '%s\n' "${!targets[@]}" | sort | tr '\n' ' ' | sed 's/ $//')"
else
  echo "mode=none"
  echo "targets="
fi

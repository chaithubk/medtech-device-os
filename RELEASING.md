# Releasing medtech-device-os

Releases come from `.github/workflows/release.yml`. Nobody tags by hand.

## Cut a release

**Actions → Release → Run workflow** (branch `main`), then choose:

| Input | Effect |
|---|---|
| `bump_type` | `patch`, `minor` or `major`, counted from the last final release |
| `prerelease` | `true` (default): next release candidate `vX.Y.Z-rc.N`. `false`: final `vX.Y.Z`, rebuilt and re-verified, not promoted from an rc |
| `custom_version` | optional `X.Y.Z` override; must be greater than the last final release |

Then approve the **Publish release** job when the run reaches it. The release notes are rendered from `.github/release-notes/release.md`: version, base Yocto release and commit, quick start, the changelog generated from Conventional Commit subjects since the last final release, the E2E evidence table (on-device and device-to-cloud checks), assets and verification.

## What the pipeline enforces

1. **Plan release:** the run is on `main`, the computed tag does not exist yet, and there are commits since the last final release.
2. **Build and verify:** the same jobs as `main` (`build-image.yml`):
   - layers pinned by `yocto/layers.lock`;
   - SPDX SBOM on;
   - `MEDTECH_IMAGE_VERSION` stamped into `/etc/medtech-release`;
   - packaging and bundle verification;
   - the QEMU E2E smoke against the packaged artifact.

   The main sstate cache is restored read-only, so a release never writes the cache.
   If no cache entry exists (evicted after 7 days unused), the build fails at setup
   instead of starting a cold build near the 6 h limit: run Actions → Nightly on
   `main`, then retry. The release build stops at the first failed task (no `-k`).
3. **Raspberry Pi image:** `build-raspberrypi.yml` builds and packages the Raspberry Pi 4 SD card image in parallel, with the same version stamp. Its contents are checked, but it is not started on a board. If it fails, nothing is published.
4. **Publish release:** waits for approval on the `release` environment, then:
   - re-checks `SHA256SUMS` and requires passing on-device and device-to-cloud evidence and exactly one SBOM;
   - creates an annotated tag on the exact commit that was built, only at publish time;
   - attests build provenance for the bundle, SBOM and manifest;
   - creates the release as a draft, attaches every asset, then publishes it.

Any failed gate means no release and no tag. Fix it on `main` and run the workflow again.

## Versioning

SemVer tags (`vX.Y.Z`, `vX.Y.Z-rc.N`). The version is stamped into the image as `IMAGE_VERSION` in `/usr/lib/os-release`, alongside Poky's base OS version and the source commit as `BUILD_ID`. Policy and bump rules: [docs/maintainers/release-process.md](docs/maintainers/release-process.md).

## Release assets

| Asset | Contents |
|---|---|
| `core-image-medtech-qemuarm64-<tag>-bundle.tar.gz` | rootfs ext4, kernel, dtb, SBOM, metadata |
| `core-image-medtech-qemuarm64-<tag>-manifest.json` | build commit, contract pin, per-file sha256 |
| `core-image-medtech-qemuarm64-<tag>.spdx.tar.zst` | SPDX 2.2 SBOM from `create-spdx` |
| `core-image-medtech-qemuarm64-<tag>-e2e-evidence.png` / `.html` | what was tested, component versions, every E2E check, the dashboard as rendered |
| `core-image-medtech-raspberrypi4-64-<tag>.wic.gz` / `.wic.bmap` | Raspberry Pi 4 SD card image and its block map, not tested on a board |
| `core-image-medtech-raspberrypi4-64-<tag>.manifest` | packages in the Raspberry Pi image |
| `core-image-medtech-raspberrypi4-64-<tag>.spdx.tar.zst` | SPDX 2.2 SBOM of the Raspberry Pi image, without the boot firmware |
| `SHA256SUMS` | checksums of all of the above |

Verify a download:

```bash
sha256sum -c SHA256SUMS
gh attestation verify core-image-medtech-qemuarm64-<tag>-bundle.tar.gz --repo chaithubk/medtech-device-os
```

## One-time repository settings

These are set by a maintainer in GitHub settings. Nothing in this repository can enforce them.

- **Environment `release`:** add required reviewers. Without them, publish runs without approval.
- **Immutable releases:** turn on (Settings → General → Releases), so a published release's assets and tag cannot change.
- **Tag ruleset for `v*`:** block update and deletion, so a published tag never moves. Do not enable "Restrict creations": the release job creates the tag with `GITHUB_TOKEN`, which cannot bypass a ruleset, so publishing would fail.

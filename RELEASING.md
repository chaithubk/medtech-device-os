# Releasing medtech-device-os

Releases come from `.github/workflows/release.yml`. A maintainer pushes an annotated tag on a commit that is already on `main`; CI does the rest.

| Tag | Result |
|---|---|
| `vX.Y.Z-rc.N` | Prerelease |
| `vX.Y.Z` | Release, marked latest. Rebuilt and re-verified from its own tag, not promoted from an rc |

## Cut a release

```bash
git fetch origin && git switch --detach origin/main
git tag -a v2.0.0-rc.1 -m "v2.0.0-rc.1: <one-line summary>" -m "<what changed and why it matters>"
git push origin v2.0.0-rc.1
```

The tag annotation becomes the top of the release notes.

## What the pipeline enforces

1. **Validate release tag:** the tag is `vX.Y.Z` or `vX.Y.Z-rc.N` and annotated, its commit is on `main`, and no release exists for it yet.
2. **Build and verify:** the same jobs as `main` (`device-build-smart.yml`):
   - layers pinned by `yocto/layers.lock`;
   - SPDX SBOM on;
   - `MEDTECH_IMAGE_VERSION` stamped into `/etc/medtech-release`;
   - packaging and bundle verification;
   - the QEMU E2E smoke against the packaged artifact.

   The main sstate cache is restored read-only, so a release never writes the cache.
3. **Publish release:** waits for approval on the `release` environment, then:
   - re-checks `SHA256SUMS` and requires passing E2E evidence and exactly one SBOM;
   - attests build provenance for the bundle, SBOM and manifest;
   - creates the release as a draft, attaches every asset, then publishes it.

Any failed gate means no release. Fix it on `main` and cut the next rc.

## Release assets

| Asset | Contents |
|---|---|
| `core-image-medtech-qemuarm64-<tag>-bundle.tar.gz` | rootfs ext4, kernel, dtb, SBOM, metadata |
| `core-image-medtech-qemuarm64-<tag>-manifest.json` | build commit, contract pin, per-file sha256 |
| `core-image-medtech-qemuarm64-<tag>.spdx.tar.zst` | SPDX 2.2 SBOM from `create-spdx` |
| `core-image-medtech-qemuarm64-<tag>-e2e-evidence.png` / `.html` | what was tested, component versions, every E2E check, the dashboard as rendered |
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
- **Tag ruleset for `v*`:** restrict creation to maintainers, and block update and deletion.

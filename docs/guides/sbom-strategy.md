# SBOM Strategy - MedTech Device OS

## Overview

MedTech Device OS generates an SPDX 2.2 SBOM with Yocto's native `create-spdx`
class. CI, nightly and release builds always enable it; an image build without an
SBOM fails. Local builds default to off to save time.

## Default behavior

- CI (`.github/workflows/build-image.yml`): SPDX always ON.
- Local builds: OFF unless `MEDTECH_ENABLE_SPDX=1` in `yocto/build/conf/local.conf`.

When OFF, no `do_create_spdx` tasks are added.
When ON, Yocto runs SPDX generation tasks and CI collects the outputs.

## Configuration

`yocto/conf/local.conf.sample` contains:

```bitbake
MEDTECH_ENABLE_SPDX ?= "0"
INHERIT:append = "${@' create-spdx' if (d.getVar('MEDTECH_ENABLE_SPDX') or '').strip().lower() in ('1', 'true', 'yes', 'on') else ''}"

SPDX_PRETTY = "1"
SPDX_ARCHIVE_COMPRESS = "gz"
SPDX_INCLUDE_SOURCES = "0"
SPDX_DEPLOY_DIR = "${DEPLOY_DIR_IMAGE}/spdx"
```

## CI / Workflow usage

### Image build workflow

Workflow: `.github/workflows/build-image.yml`, called by `ci.yml`, `nightly.yml` and `release.yml`.

- SPDX is on for every image build, PRs included, so task hashes match the sstate cache.
- A build that collects no SPDX archive fails. Releases attach it as `<image>-<tag>.spdx.tar.zst`.

## Output and artifact locations

With SPDX on:

1. Yocto writes SPDX output to:
  `yocto/build/tmp/deploy/images/qemuarm64/spdx/`
2. `scripts/process-sbom.sh` copies files to:
  `sbom/`
3. Workflows copy collected files to:
  `artifacts/spdx/`
4. Workflows always write:
  `artifacts/spdx-status.txt`

`spdx-status.txt` includes:

- `spdx_enabled=true|false`
- `spdx_files_collected=<count>`
- timestamp and a summary note

## Standards and tooling

Generated SPDX output remains compatible with:

- SPDX 2.2 (standardised as ISO/IEC 5962:2021)
- NTIA minimum SBOM elements
- Trivy, Anchore, OWASP Dependency-Check, SPDX tooling

## Status Notes

### Current

- SPDX 2.2 generation (`create-spdx`) is always on for image builds in CI, nightly
  and release (`.github/workflows/build-image.yml`)
- An image build without exactly one SPDX archive fails, and every GitHub Release
  ships the SBOM with build provenance attestation (`.github/workflows/release.yml`)
- `scripts/generate-sbom.sh` is maintained as a compatibility wrapper that
  delegates to SPDX processing
- Vigiles CVE scanning is opt-in for local builds only (`MEDTECH_ENABLE_VIGILES=1`,
  see `scripts/README.md`)

### Planned

- CVE report on releases (deferred, see [ADR-006](../adr/ADR-006-cicd-release-pipeline.md#alternatives-rejected))

### Investigating

- Optional CycloneDX export derived from SPDX outputs for consumers that require
  CycloneDX specifically

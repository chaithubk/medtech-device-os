# ADR-006 — CI/CD and release pipeline

| Field | Value |
|---|---|
| **ADR ID** | ADR-006 |
| **Title** | CI/CD and release pipeline on free GitHub-hosted runners |
| **Status** | Accepted |
| **Date** | 2026-12-14 |
| **Deciders** | Platform engineering (device-os maintainer) |
| **Affected Repos** | `medtech-device-os` |

---

## Context

`core-image-medtech` must be built, booted and released with an SBOM on free public
runners only: 4 vCPU, no KVM, a 6 h job limit, and a 10 GB Actions cache evicted after
7 days unused. A cold scarthgap build takes about 4 h; a warm one 10–15 min.

## Decision

| # | Decision | Why |
|---|---|---|
| 1 | Three workflows over one reusable build: `ci.yml` (PRs, `main`), `nightly.yml`, `release.yml`, all calling `build-image.yml` | A release passes exactly the gates `main` passes |
| 2 | `ci.yml` is tiered by changed paths; the single required check is the `CI Status` aggregate | Minutes of feedback for non-image changes; branch protection never changes when jobs do |
| 3 | Only `main` pushes and the warm nightly write the sstate cache; PRs and releases restore read-only | Untrusted or unreleased content never seeds a release |
| 4 | Nightly every 3 days, skipped when `main` is unchanged and the last build is under 5 days old; a monthly cold build with no cache | Keeps the cache inside the eviction window; the cold build checks reproducibility and cache poisoning |
| 5 | Release is one click (Actions → Release) with approval on the `release` environment | One deliberate human gate; no manual tagging |
| 6 | Every release, rc or final, is rebuilt and re-verified from its own commit | Each published asset was built for its own tag |
| 7 | The tag is created only at publish, after a draft release holds every asset | A failed run leaves no tag and nothing to clean up |
| 8 | Base layers pinned by commit in `yocto/layers.lock`; services pinned by `SRCREV` | The same commit always builds from the same inputs |
| 9 | Every image build boots the packaged bundle in QEMU and runs the E2E check, which writes boot evidence | No image is released without proof it runs |
| 10 | SPDX 2.2 on for every image build; a build without exactly one SBOM fails | No release without an SBOM ([ADR-005](ADR-005-spdx-sbom.md)) |
| 11 | One image and one version series, identified by os-release `IMAGE_VERSION` and `BUILD_ID`; major version tracks the Yocto LTS | Matches Yocto community practice ([versioning policy](../maintainers/release-process.md)) |
| 12 | The MQTT broker listens on the device only; the E2E check asserts it | No network-exposed broker in the product |

## Alternatives rejected

| Alternative | Reason |
|---|---|
| Cold build on every release | About 4 h, too close to the 6 h limit |
| Promote an rc's assets to final | Two tags would share one build |
| kas for layer management | Extra tooling for three layers |
| Daily nightly | Mostly rebuilds an unchanged tree |
| CVE scan in every release | Scarthgap `cve-check` NVD fetches are slow on runners; Vigiles stays opt-in locally. `cve-scan.yml` checks the finished SBOMs every night instead |

## Consequences and mitigations

| Risk | Mitigation |
|---|---|
| Releases need a warm cache | The release build fails at setup if nothing was restored (`require_warm_cache`), instead of starting a cold build. Run Actions → Nightly, then retry |
| A failing release build runs on past the first error | Release builds run without `-k` (`keep_going: false`); CI and nightly keep `-k` to surface every failure |
| QEMU TCG is slow (about 5 min) and emulates arm64, not the board | E2E checks use functional assertions with generous timeouts, not timing. Hardware evidence comes from the Raspberry Pi 4 in Stage 2 |

## References

- [CI/CD guide](../maintainers/ci-cd.md), [RELEASING.md](../../RELEASING.md)
- [How the pipeline got here](../learnings/2026-12-cicd-pipeline-rework.md)
- IEC 62304 clauses 5.8 (release) and 8 (configuration management)

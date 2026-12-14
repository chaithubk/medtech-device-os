# ADR-006 — CI/CD and release pipeline on free GitHub-hosted runners

| Field | Value |
|---|---|
| **ADR ID** | ADR-006 |
| **Title** | CI/CD and release pipeline on free GitHub-hosted runners |
| **Status** | Accepted |
| **Date** | 2026-12-14 |
| **Deciders** | Platform engineering (device-os maintainer) |
| **Affected Repos** | `medtech-device-os` (primary); `medtech-platform` (consumes release tags) |
| **Implemented in** | #60, #61, #62, #63, #64, #65 |

---

## Context

The pipeline was built when a cold scarthgap build took about 4 h 10 min against the
6 h job limit. Several shortcuts from that period had turned into defects by
December 2026 (audited at `fabdb66`):

- **Release by promotion.** A release copied a past CI artifact, located by parsing a
  `dev-*` tag. The tag step failed on a stale token, but it was `continue-on-error`, so
  CI stayed green and no tags were created after May. No release had been cut since v1.0.0.
- **Nothing booted the image.** No workflow ran QEMU; `tests/device/` asserted
  directories and formats that no longer existed.
- **Unpinned base layers.** `git clone -b scarthgap --depth 1` meant two builds of one
  commit could use different poky and meta-openembedded revisions.
- **SBOM optional.** SPDX was off by default, so a release could ship without one.
- **A second image and release series.** `core-image-minimal` had its own workflow and
  tags, and verified nothing that ships.

Constraints that still hold:

| Constraint | Value | Consequence |
|---|---|---|
| Cost | Free public runners and the free Actions cache only | No larger runners, no paid storage, never raise the cache limit |
| Job limit | 360 min | A cold build fits but has little margin; releases cannot be cold |
| Actions cache | 10 GB per repo, evicted after 7 days unused | Pruned sstate is about 1.3 GB; a build every 3 days keeps it warm |
| CPU | 4 vCPU, no KVM for aarch64 | QEMU runs under TCG; give it 1 GB RAM |
| Artifact retention | up to 90 days | Release evidence lives on the GitHub Release, not only in a run |

## Decisions

### 1. Three workflows over one shared build definition

| Workflow | Trigger | Role |
|---|---|---|
| `ci.yml` | PRs, pushes to `main` | Tiered by changed paths: static checks always, recipe check for recipe-only PRs, image build and QEMU E2E for image-affecting changes |
| `build-image.yml` | `workflow_call` | The only definition of the image gates, reused by CI, nightly and release |
| `nightly.yml` | every 3 days, monthly cold, manual | Cache warmth and drift detection |
| `release.yml` | `workflow_dispatch` on `main` | Release train |

The required check is the `CI Status` aggregate job, so branch protection does not
change when jobs are added or skipped. No step uses `continue-on-error`.

### 2. sstate cache: one writer, read-only consumers

- Only pushes to `main` and the warm nightly save the cache. PRs and releases restore it
  read-only, so untrusted or unreleased content never seeds objects a release reuses.
- The key carries the `yocto/layers.lock` hash for traceability and falls back to the
  newest entry; sstate objects are keyed by task hash, so the fallback is safe.
- A monthly cold build restores and saves nothing. It is the reproducibility and
  cache-poisoning check.

*Rejected:* a cold build per release (about 4 h, too close to the job limit).

### 3. Nightly every 3 days, skipped when unchanged

Runs inside the 7-day eviction window. It skips when `main` equals the head of the last
run whose image build ran and that run is less than 5 days old. Skipped runs are
expected and are not failures.

*Rejected:* a daily nightly. It is free, but most runs would rebuild an unchanged tree.

### 4. One-click release with environment approval

Actions → Release takes `bump_type`, `prerelease` and an optional `custom_version`.

1. **Plan:** require `main`, compute the next SemVer from the last final tag (`-rc.N`
   auto-increments), refuse an existing tag or an empty range, and write a categorized
   changelog from Conventional Commits.
2. **Build:** `build-image.yml` from the release commit, read-only cache.
3. **Publish** in the `release` environment (required reviewers): verify `SHA256SUMS`
   and the E2E evidence, require exactly one SBOM, require os-release `IMAGE_VERSION`
   to equal the tag and `BUILD_ID` to equal the commit, attest build provenance, then
   create a draft, upload assets, create the annotated tag and publish.

The tag is created only when the release publishes, so a failed run leaves nothing to
clean up.

*Changed from the first proposal:* a person pushing an annotated tag. Rejected because it
adds a manual step and differs from the release flow in the service repositories.

### 5. Every release is built and verified from its own commit

A final release rebuilds and re-runs every gate. It never copies an rc's artifacts, so
each published asset was built and verified for its own tag.

*Rejected:* promoting the rc's assets (faster, but two tags would share one build).

### 6. Pinned inputs

`yocto/layers.lock` pins each layer by repository, branch and commit. `yocto-setup`
and `scripts/quick-setup.sh` check out those commits. Service recipes pin `SRCREV`.

*Rejected:* kas. It is the standard in larger projects but adds tooling this repo does
not need for three layers.

### 7. QEMU E2E is a build gate, with evidence

`scripts/e2e-qemu.sh` boots the bundle exactly as a user downloads it and checks that
the MedTech units start with no `[FAILED]` units, the broker refuses off-device
connections, `/api/state` is Connected with fresh and advancing data, and the
dashboard renders in headless Chromium. It writes `evidence.md/.html/.png`, which the
release attaches.

The boot gate waits for the MedTech units, not `multi-user.target`, because the
first-boot SSH wizard holds that target until a key is entered.

### 8. SBOM on every image build

SPDX 2.2 (`create-spdx`) is always on, which also keeps task hashes equal to the cache.
An image build without exactly one SPDX archive fails. See [ADR-005](ADR-005-spdx-sbom.md).

### 9. One image, one version series

`core-image-minimal`, its workflow and its release series are retired. Releases use
plain `vX.Y.Z` tags; v2.0.0 starts the new series because v1.0.0 already exists.
Versioning follows the Yocto community pattern: os-release(5) `IMAGE_ID`,
`IMAGE_VERSION` and `BUILD_ID`, with the major version tied to the Yocto LTS
(2.x = scarthgap). See [release-process.md](../maintainers/release-process.md).

A minimal image may return temporarily as a machine-matrix entry for i.MX8MP-EVK
bring-up in Stage 2, and is removed once the MedTech image boots on the board.

### 10. CVE report deferred

Vigiles stays opt-in for local builds. Scarthgap `cve-check` needs NVD fetches that are
slow on runners. Revisit before the first non-prerelease that leaves the lab.

### 11. Broker stays on the device

Mosquitto listens on loopback only, and the E2E test asserts it. Release images use
`public-hardened` SSH only; the `internal-keyed` mode that baked a key from a CI secret
is removed.

## Consequences

### Positive

- A release is one click, traceable from tag to commit to SBOM, provenance attestation
  and boot evidence.
- PR feedback is minutes for non-image changes; image changes are proven by a boot.
- Zero cost: everything runs on free runners and the free cache.

### Negative

- Releases depend on a warm cache. If it is evicted, the release run is a cold build
  close to the 6 h limit; run the nightly first.
- QEMU under TCG is slow (about 5 min for boot and checks) and tests arm64 emulation, not
  hardware.
- The image build still uses `bitbake -k`. A failed task still fails the job, but the
  release continues past the first error before failing.

## Follow-up

| Item | Status |
|---|---|
| Explicit loopback `mosquitto.conf` (the `conf.d` drop-in is never included) | Planned: `fix/mosquitto-explicit-config` |
| Separate debug image with SSH and an open broker, dispatch-only, never released | Planned: `feat/debug-image-flavor` |
| Remove SSH and the first-boot wizard from the production image | Needs sign-off on field-service access |
| Nightly PR that bumps `layers.lock` when upstream is green | Not started |
| `release-facts.json` (layer SHAs, service versions, contract version, model hash) | Not started |
| Immutable releases and a `v*` tag ruleset | Repository settings, owner action |

## References

- [CI/CD guide](../maintainers/ci-cd.md), [RELEASING.md](../../RELEASING.md),
  [versioning policy](../maintainers/release-process.md)
- IEC 62304 clauses 5.8 (release) and 8 (configuration management)
- os-release(5); Yocto Project reproducible builds

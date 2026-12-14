# Learnings: CI/CD pipeline rework (December 2026)

How the device-os pipeline changed in #60–#67 and what we took from it. The resulting
design is [ADR-006](../adr/ADR-006-cicd-release-pipeline.md).

## Starting point (audited at `fabdb66`)

The pipeline was built when a cold build took about 4 h 10 min against the 6 h job
limit. Shortcuts from that period had turned into defects:

| Finding | Effect |
|---|---|
| Release copied a past CI artifact, found by parsing a `dev-*` tag | The tag step failed on a stale token; no release after v1.0.0 (May 2026) |
| `continue-on-error` on tagging and uploads | CI stayed green while tagging failed for months |
| Nothing booted the image; `tests/device/` asserted paths that no longer existed | No runtime evidence for any build |
| `git clone -b scarthgap --depth 1` for poky and meta-openembedded | Two builds of one commit could use different layers |
| SPDX off by default | A release could ship without an SBOM |
| Separate `core-image-minimal` workflow and release series | Verified an image nobody deploys |
| `internal-keyed` SSH mode baked a CI secret into images | A secret could reach a shipped image |

## What changed

| PR | Change |
|---|---|
| #60 | Removed dead actions and the failing CI tag steps |
| #61 | `yocto/layers.lock`; layers checked out by commit |
| #62 | QEMU E2E check with evidence (services, device-only broker, dashboard in Chromium) |
| #63 | One-click `release.yml` with environment approval and provenance attestation |
| #64 | Split into `ci.yml`, `nightly.yml` and reusable `build-image.yml`; `CI Status` aggregate |
| #65 | Retired the promotion workflows, `core-image-minimal` and `internal-keyed`; os-release versioning |
| #67 | Release refuses a cold build and stops at the first failed task |

## Lessons

1. **`continue-on-error` hides outages.** A tagging failure stayed green for seven
   months. Fail the job, or do not run the step.
2. **Re-evaluate shortcuts when the constraint moves.** Sstate caching cut builds from
   hours to minutes; the promotion path built for 5-hour builds was never revisited.
3. **A README is not evidence.** Several documented features had no caller in CI.
   Verify claims in workflows and tests.
4. **Boot gates must wait for what matters.** The first E2E run timed out because the
   first-boot SSH wizard holds `multi-user.target`; the gate now waits for the MedTech
   units.
5. **Dead config looks like live config.** `mosquitto/conf.d/medtech.conf` is never
   included by the stock `mosquitto.conf`; only a runtime test exposed it.
6. **Count skipped runs correctly.** The nightly gate first treated skipped runs as
   green builds; it now looks for the last run whose image build actually ran.

## Open items

- Explicit loopback `mosquitto.conf` to replace the unused `conf.d` drop-in.
- A dispatch-only debug image (SSH, open broker), never released.
- Decide field-service access, then remove SSH and the first-boot wizard from production.
- Nightly PR that bumps `layers.lock` when upstream is green.
- `release-facts.json` (layer SHAs, service versions, contract version, model hash).

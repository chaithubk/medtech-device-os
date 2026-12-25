# Documentation Index

Canonical index for all project documentation.
Use [readme.md](readme.md) for the quick entry page.

## Quick Navigation

| Goal | Start Here |
|---|---|
| Run the latest release in QEMU | [Quick Start for Users](getting-started/quick-start-user.md) |
| Build from source | [Quick Start for Developers](getting-started/quick-start-developer.md) |
| Choose the dev or release image | [Dev and release image](guides/dev-vs-release-image.md) |
| SSH troubleshooting | [SSH Provisioning Guide](guides/ssh-provisioning.md) |
| Deployment troubleshooting | [Deployment Troubleshooting](guides/deployment-troubleshooting.md) |
| Build and Yocto workflow details | [Build Guide](guides/build-guide.md) |
| Recipe authoring guidance | [Recipe Authoring Guide](guides/recipes.md) |
| Command reference | [Quick Reference](reference/quick-reference.md) |
| Architecture and service flow | [Architecture Reference](reference/architecture-reference.md) |
| Layer organization | [Layer Structure Reference](reference/layer-structure.md) |
| CI/CD pipeline | [CI/CD Guide](maintainers/ci-cd.md) |
| Release process | [Release Process](maintainers/release-process.md) |
| Why the pipeline is built this way | [ADR-006 CI/CD and Release Pipeline](adr/ADR-006-cicd-release-pipeline.md) |

## Full File Index

### Getting Started

| File | Purpose | Audience |
|---|---|---|
| [Quick Start for Users](getting-started/quick-start-user.md) | Download and run a prebuilt image quickly | Users |
| [Quick Start for Developers](getting-started/quick-start-developer.md) | Build and boot from source | Developers |

### Security and Access

| File | Purpose | Audience |
|---|---|---|
| [First Boot Setup](guides/first-boot-setup.md) | First-boot SSH onboarding for public images | Users |
| [Connect to the Cloud](guides/connect-cloud.md) | Send device telemetry to medtech-telemetry-cloud | Users |
| [Add Bedside Users](guides/bedside-users.md) | Let someone sign in and acknowledge alarms | Users |
| [Dev and release image](guides/dev-vs-release-image.md) | Why there are two images, which to run, how to log in | Everyone |
| [SSH Provisioning Guide](guides/ssh-provisioning.md) | Standard SSH setup and troubleshooting | Everyone |
| [Advanced SSH Provisioning](guides/ssh-provisioning-advanced.md) | Implementation details and environment chain | Maintainers |

### Build and Development

| File | Purpose | Audience |
|---|---|---|
| [Build Guide](guides/build-guide.md) | Build workflow, options, and operational notes | Developers |
| [Recipe Authoring Guide](guides/recipes.md) | Recipe structure, conventions, and examples | Recipe authors |
| [Layer Structure Reference](reference/layer-structure.md) | Layout and conventions for the custom layer | Developers |
| [Architecture Reference](reference/architecture-reference.md) | Runtime architecture and service dependencies | Developers/Architects |
| [Board Options](reference/board-options.md) | Which boards are tested, planned or considered | Everyone |

### Operations and Compliance

| File | Purpose | Audience |
|---|---|---|
| [Deployment Troubleshooting](guides/deployment-troubleshooting.md) | QEMU, SSH, SCP, and boot diagnostics | Everyone |
| [Disk Optimization Guide](guides/disk-optimization.md) | Build storage and image size optimization | Build engineers |
| [SBOM Strategy](guides/sbom-strategy.md) | SBOM generation and release compliance workflow | Security/Compliance |
| [Quick Reference](reference/quick-reference.md) | High-frequency command cheat sheet | Everyone |

### Maintainers

| File | Purpose | Audience |
|---|---|---|
| [CI/CD Guide](maintainers/ci-cd.md) | CI/CD workflow design and guardrails | Maintainers |
| [Release Process](maintainers/release-process.md) | Versioning policy (SemVer, os-release fields, Yocto LTS alignment) | Maintainers |

### Architecture Decision Records

| File | Decision |
|---|---|
| [ADR-004](adr/ADR-004-qemu-arm64-validation.md) | QEMU arm64 as the Stage 1 validation target |
| [ADR-005](adr/ADR-005-spdx-sbom.md) | SPDX 2.2 for the SBOM |
| [ADR-006](adr/ADR-006-cicd-release-pipeline.md) | CI/CD and release pipeline on free GitHub-hosted runners |
| [ADR-007](adr/ADR-007-litert-device-runtime.md) | LiteRT 2.5.0 from source replaces the TFLite 2.14 recipe |
| [ADR-008](adr/ADR-008-cloud-bridge.md) | Separate one-way bridge sends telemetry to the cloud |

### Design Proposals

| File | Status |
|---|---|
| [Safe device updates](design/safe-device-updates.md) | Proposed, for later: install updates safely and go back if they fail |

### Learnings

| File | Purpose |
|---|---|
| [CI/CD pipeline rework (2026-12)](learnings/2026-12-cicd-pipeline-rework.md) | What the pipeline was, what changed, lessons and open items |

### Yocto Notes

| File | Purpose |
|---|---|
| [Yocto Build Pause and Resume Notes](notes/yocto-build-pause-resume-notes.md) | Pause and resume long Yocto builds |
| [Yocto CI Failure Detection Notes](notes/yocto-ci-failure-detection.md) | CI-first failure detection and triage |
| [Yocto Fetch and Mirror Notes](notes/yocto-fetch-and-mirror-notes.md) | Source fetch failures and mirror strategy |
| [Yocto Generated Config Notes](notes/yocto-generated-config-notes.md) | Generated file handling and config boundaries |
| [Yocto Local Recovery Notes](notes/yocto-local-recovery-notes.md) | Recovery playbook for broken local state |
| [Yocto Single Recipe Build Notes](notes/yocto-single-recipe-build-notes.md) | Why single-recipe builds still consume space |

## Contributing Rules

1. Keep this file as the complete index.
2. Keep [readme.md](readme.md) as a lightweight entry page.
3. Use lowercase-dash names for new documents.
4. Use relative links and verify them after changes.

## See Also

- [Documentation Entry Page](readme.md)
- [Project README](../README.md)
- [Testing Guide](../TESTING.md)

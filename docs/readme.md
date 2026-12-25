# MedTech Device OS Documentation

This page is the documentation entry point. Use it to pick the right path quickly.
For the complete file-by-file index, see [index.md](index.md).

## Start Here

- I want to run a release image: [Quick Start for Users](getting-started/quick-start-user.md)
- I want to build from source: [Quick Start for Developers](getting-started/quick-start-developer.md)
- I need copy-paste commands: [Quick Reference](reference/quick-reference.md)
- I cannot connect over SSH: [SSH Provisioning Guide](guides/ssh-provisioning.md)

## By Role

### Users

- [Quick Start for Users](getting-started/quick-start-user.md)
- [First Boot Setup](guides/first-boot-setup.md)
- [Connect the Device to the Cloud](guides/connect-cloud.md)
- [Add Bedside Users](guides/bedside-users.md)
- [Dev and release image](guides/dev-vs-release-image.md)
- [Deployment Troubleshooting](guides/deployment-troubleshooting.md)

### Developers

- [Quick Start for Developers](getting-started/quick-start-developer.md)
- [Build Guide](guides/build-guide.md)
- [Recipe Authoring Guide](guides/recipes.md)
- [Layer Structure Reference](reference/layer-structure.md)
- [Architecture Reference](reference/architecture-reference.md)

### Maintainers

- [CI/CD Guide](maintainers/ci-cd.md)
- [Release Process](maintainers/release-process.md)
- [SBOM Strategy](guides/sbom-strategy.md)
- [ADR-006 CI/CD and Release Pipeline](adr/ADR-006-cicd-release-pipeline.md)
- [ADR-007 LiteRT Device Runtime](adr/ADR-007-litert-device-runtime.md)
- [ADR-008 Cloud Bridge](adr/ADR-008-cloud-bridge.md)
- [Proposed: Safe Device Updates](design/safe-device-updates.md)
- [Releasing](../RELEASING.md)

## Documentation Standards

- Keep task details in the target guide, not in hub pages.
- Use relative links and lowercase-dash file names.
- Treat [index.md](index.md) as the canonical complete index.

## Related Project Docs

- [Project README](../README.md)
- [Testing Guide](../TESTING.md)

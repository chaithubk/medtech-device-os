# Release process

The release procedure, assets and repository settings are in [RELEASING.md](../../RELEASING.md). This page covers the versioning policy behind it.

## Versioning

MedTech Device OS follows the conventions the Yocto Project uses for Poky, applied to the product layer.

| Identifier | Example | Meaning | Where it appears |
|---|---|---|---|
| Product version | `2.0.0`, `2.0.0-rc.1` | SemVer 2.0 of the device OS release | git tag `v2.0.0`, release title, asset names, `IMAGE_VERSION` in `/usr/lib/os-release`, `/etc/medtech-release` |
| Build ID | `4652a51c66ac` | medtech-device-os commit the image was built from | `BUILD_ID` in `/usr/lib/os-release`, `/etc/medtech-release`, manifest `build_commit` |
| Base OS | `5.0.22 (scarthgap)` | Poky `DISTRO_VERSION` / `DISTRO_CODENAME`, from the layer pinned in `yocto/layers.lock` | `VERSION_ID`, `VERSION_CODENAME` in `/usr/lib/os-release`, release notes |
| Layer pins | `poky 0096c7084e2b` | exact layer commits | `yocto/layers.lock`, release notes, E2E evidence |

`/usr/lib/os-release` uses the os-release(5) fields for image-based systems (`IMAGE_ID`, `IMAGE_VERSION`, `BUILD_ID`, `VARIANT`), set by `meta-medtech/recipes-core/os-release/os-release.bbappend`. `ID` is the distro name (`medtech`, from `meta-medtech/conf/distro/medtech.conf`, which builds on Poky). Poky's `VERSION_ID` and `VERSION_CODENAME` stay unchanged, so tooling that keys off the base OS version keeps working.

Development builds that are not releases report `IMAGE_VERSION=0.0.0-dev` with their commit as `BUILD_ID` (defaults in `meta-medtech/conf/layer.conf`).

### When to bump

| Bump | When |
|---|---|
| major | Yocto LTS migration, a breaking MQTT topic or contract change on the device, a removed service or interface, or a change that needs a reflash procedure change |
| minor | A new service capability, a service version bump with new behaviour, a new image feature |
| patch | Fixes, security updates within the same Yocto LTS point series, layer pin bumps with no interface change |

Release candidates (`-rc.N`) come first for every major and minor version. The final `vX.Y.Z` is rebuilt from `main` and re-verified, not promoted from an rc.

### Yocto LTS alignment

- One device-os major line per Yocto LTS. 2.x is scarthgap (5.0, supported to April 2028).
- Layer pins move only through reviewed PRs to `yocto/layers.lock`. `update-versions.yml` opens one each month. Poky point releases (5.0.x) are patch or minor bumps here.
- Moving to the next LTS (Yocto 6.0) means a new major version.

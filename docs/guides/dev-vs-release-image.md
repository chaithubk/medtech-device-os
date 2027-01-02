# Dev image and release image

MedTech Device OS builds two images from the same layers. This page says why, how to
pick one, and what stops the dev image reaching a release.

| | `core-image-medtech` (release) | `core-image-medtech-dev` (dev) |
|---|---|---|
| Purpose | What ships and what CI tests | Local QEMU work and debugging |
| Serial console | First-boot SSH key wizard, then no login | `root`, no password |
| SSH (QEMU host port 2222) | `medadmin` with your key, passwordless sudo | `ssh -p 2222 root@127.0.0.1`, no password |
| First-boot key wizard | Yes | No |
| Extra tools | None | `mosquitto_sub` and `mosquitto_pub`, `systemd-analyze` |
| Service watchdog (`WatchdogSec=30s`) | On: a hung publisher or edge service is restarted | Off, so a debugger or paused process is not killed |
| MQTT broker | Per-service accounts, single-writer ACL | Same, plus a `dev` account with full access; `mosquitto_sub -t '#' -v` works as root with no flags |
| Services, contracts, MQTT topics | Same | Same |
| Released, SBOM, signed bundle | Yes | Never |

## Why two images

1. **A shipped medical-device image must not carry open access.** Empty or default
   credentials and unneeded tools are a cybersecurity finding. The release image keeps
   root locked, SSH key-only, and nothing a debugger needs.
2. **Developers still need to get in.** A locked image is hard to poke at in QEMU: you
   can't log in on the console until the wizard has a key, and you can't inspect the
   broker without a client on the device.
3. **Hardening makes this worse, not better.** Phase 2 (non-root sandboxed services,
   broker passwords and ACLs, watchdog) is applied to the release image. The dev image
   inherits all of it. Only the access items in the table differ.
4. **This is the usual Yocto answer.** Access features go in a separate dev variant,
   not behind a flag on the shipped image. Yocto itself is moving off the single
   `debug-tweaks` switch to finer features (`allow-root-login`, `allow-empty-password`,
   `empty-root-password`), which is what the dev recipe sets.

## Which one to use

| I want to | Use |
|---|---|
| Try the product or demo it | Release image: `bash scripts/download-and-run-qemu.sh` |
| Debug on the device, poke the broker, log in with no setup | Dev image |
| Check what will ship | Release image (the CI QEMU test boots exactly this) |

## Run the dev image

**Build it yourself** (dev container):

```bash
bitbake core-image-medtech-dev
bash scripts/run-qemu.sh            # boots the dev image when built, else the release image
ssh -p 2222 root@127.0.0.1          # no password; the console also logs in as root
```

To force one image: `bash scripts/run-qemu.sh --image-name core-image-medtech` (or `-dev`).
Port 2222 is forwarded on `127.0.0.1` only, so nothing else on your network can reach it.

**Download a ready-made one** (no build): the scheduled `nightly.yml` run uploads the
`qemu-image-medtech-dev` artifact, kept for 7 days. From the Actions tab, open the latest
successful *Nightly* run, download the artifact, then:

```bash
rm -rf qemu-release/extracted && mkdir -p qemu-release/extracted   # replaces the device there
unzip qemu-image-medtech-dev.zip -d qemu-release/extracted
bash scripts/run-qemu.sh
ssh -p 2222 root@127.0.0.1
```

Nightly runs every 3 days and skips when `main` is unchanged, so run *Nightly* by hand
(`workflow_dispatch`) if the latest artifact has expired.

## Run the release image

```bash
bash scripts/download-and-run-qemu.sh            # always the release image
bash scripts/run-qemu.sh --image-name core-image-medtech   # a locally built release image
```

On first boot paste your SSH public key into the serial console, then
`ssh -p 2222 medadmin@127.0.0.1`. See [First boot setup](first-boot-setup.md).

## What keeps dev content out of releases

- `release.yml` never builds the dev image.
- `scripts/verify-release-package.sh` fails a bundle if the image name ends in `-dev`,
  if the rootfs manifest lists `mosquitto-clients`, `systemd-analyze`, `gdb`, `gdbserver`
  or `strace`, or if `firstboot-ssh-setup` is missing.
- `build-image.yml` already fails the release build on debug and `-dev` packages.
- The dev image is never packaged, has no SBOM, and is never attached to a GitHub release.

## Pipeline cost

The dev image reuses every package of the release image, so it only assembles a second
rootfs: measured 1 min 46 s after a 4 min 18 s release build on a warm cache.

| Workflow | Dev image |
|---|---|
| PR and `main` (`ci.yml`) | Built only when the change touches image recipes, `medtech-image.bbclass`, `openssh` or `firstboot-ssh-setup` |
| Nightly | Always built, uploaded as `qemu-image-medtech-dev` (7 days) |
| Release | Never |

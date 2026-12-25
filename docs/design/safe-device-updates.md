# Design: safe device updates

| | |
|---|---|
| **Status** | Proposed. An idea for later; nothing is built or scheduled |
| **Date** | 2026-12-25 |
| **Author** | Krishna Chaithanya ([@chaithubk](https://github.com/chaithubk)) |
| **Runs on** | QEMU (a software emulator) first, then a Raspberry Pi 4 |

This is a hobby and learning project. It uses made-up patient data and hardware that anyone
can buy.

## In short

Keep two copies of the system on the device. Install an update to the copy that is not in
use, then restart into it. If the new version does not work, the device goes back to the old
one by itself.

Two open source tools do most of the work:

- **RAUC** checks and installs the update.
- **U-Boot** runs when the device powers on and picks which copy to start.

## The problem today

- The device cannot update itself. A new version means replacing everything.
- There is only one copy of the system. If an update went wrong, there would be nothing to
  go back to.
- Passwords and bedside users are stored inside that copy, so replacing it would erase them.
- In QEMU the system starts directly, so nothing can choose between two copies.

## What we want

1. An update never touches the copy that is running.
2. The device accepts only updates signed with our key.
3. If the new version does not start, or its services do not work, the old one comes back
   without anyone's help.
4. Passwords, users and settings are kept.

## What we leave out for now

- Downloading updates from the cloud. The first version installs a file copied to the device.
- Updating many devices at once.
- Changing what the `medadmin` account is allowed to do.
- Checking the running system for tampering. This can be added later.

## How it works

### Storage is split into four parts

| Part | What it holds |
|---|---|
| Start-up | U-Boot's start-up script and a count of tries left |
| Copy A | A complete system, read-only while it runs |
| Copy B | A second complete system, read-only while it runs |
| Data | Passwords, users and settings, shared by both copies |

Each copy is 512 MB today, so two copies need about 1 GB.

### Steps of an update

```mermaid
flowchart TD
    A[Copy the update file to the device] --> B{Signed with our key?}
    B -- No --> C[Refuse it. Nothing changes]
    B -- Yes --> D[Install to the unused copy]
    D --> E[Restart into the new version]
    E --> F{Is everything working?}
    F -- Yes --> G[Keep the new version]
    F -- No --> H{Any of the 3 tries left?}
    H -- Yes --> E
    H -- No --> I[Go back to the old version]
```

"Working" means the message broker, vitals publisher, sepsis analytics and bedside page are
all running properly.

### What moves to the data part

| What | Where it is today |
|---|---|
| Broker passwords and access list | `/var/lib/medtech/mqtt` |
| Bedside users | `/var/lib/medtech/ui` |
| Cloud connection | `/var/lib/medtech/cloud` |
| SSH login key for `medadmin` | `/home/medadmin/.ssh` |
| The device's own SSH keys | `/etc/ssh` |

One script needs a fix. `medtech-mqtt-provision` copies the broker access list only on the
first start, so an updated device would keep the old list. It must refresh the list on every
start and leave the passwords alone.

### Signing

An update file is signed with a private key, and the device holds the matching public
certificate. Test builds use a throwaway key. The release key is stored as a GitHub secret
and never in the repo.

## Why Raspberry Pi 4

It is sold to the public, well documented, and supported by the same Yocto version we use
(Scarthgap).

| Board | Fit |
|---|---|
| **Raspberry Pi 4** (proposed) | U-Boot support comes with the standard Raspberry Pi layer. The RAUC community has a working example with two copies and a data part |
| Raspberry Pi 5 | Also possible and faster, but its U-Boot support needs one more Yocto layer on Scarthgap |

What changes compared with QEMU:

- The Pi's own start-up program runs first, then hands over to U-Boot. The rest of the flow is the same.
- Storage is an SD card, so its device names are different.
- We would add the `meta-raspberrypi` layer and build a second image for the Pi.

This is based on reading the documentation and layers. Nothing has been run on a Pi yet.

## Why RAUC

| Tool | Fit |
|---|---|
| **RAUC** (proposed) | Checks signatures, works with U-Boot and needs no server |
| SWUpdate | Also good and more flexible, but we would have to design more of it ourselves |
| Mender | Best with its own server for many devices, which we do not have |

## What we already tried

A trial by hand in QEMU on 2026-12-25, using the released v2.4.0 image:

| Test | Result |
|---|---|
| Go back to the old version | Works. A broken copy failed three times, then v2.4.0 started. We did not check its services |
| Refuse a file signed with the wrong key | Works on a PC. Not tried on the device yet |
| Remember how many tries are left | Did not work in QEMU's emulated flash memory. Works when saved in a file on the disk, so we use that |
| Install an update from the running device | Not tried yet |

## How we would test it

Three automatic tests in QEMU, on the same image that we release:

1. A good update installs, starts, and keeps the users and passwords.
2. An update signed with the wrong key is refused, and nothing changes.
3. An update with broken services goes back to the old version.

Our guess is that the first build takes 10 to 20 minutes longer, and later builds only a few
minutes longer.

QEMU cannot show these, so they need the Raspberry Pi:

- What happens if power is lost while writing to a real SD card.
- Recovery when the system freezes. This needs the Pi's built-in watchdog timer, which
  restarts a frozen device.
- Real start-up times.

**Secure boot** means the board itself refuses to start software we did not sign. The Pi 4
supports it on newer versions of its chip, but turning it on is permanent. We would leave it
off, so our signature protects the update file but not the whole start-up.

## Steps to build it

1. Agree on this design.
2. Add U-Boot, the two copies and the data part, in QEMU.
3. Add RAUC, signed updates, the health check and the three tests.
4. Include the update file in each release.
5. Build for the Raspberry Pi 4 and repeat the tests on the board.

## Risks

| Risk | What we would do |
|---|---|
| The new version changes saved data, and the old version cannot read it after going back | Keep saved data readable by the previous release |
| A service tries to write to the read-only system | Run all existing tests on the new layout |
| The signing key is lost or stolen | Decide on backup and replacement before the first signed release |
| Wi-Fi files for the Pi have an unusual license | Use a network cable and leave those files out |

## Questions to settle

1. Should the device refuse an older version, even if it is signed?
2. How do we replace the signing key on a device already in use?

## Links

- [RAUC guide](https://rauc.readthedocs.io/en/v1.12/integration.html)
- [RAUC example for Raspberry Pi](https://github.com/rauc/meta-rauc-community/tree/scarthgap/meta-rauc-raspberrypi)
- [Yocto layer for Raspberry Pi](https://github.com/agherzan/meta-raspberrypi/tree/scarthgap)
- [Raspberry Pi 4 boot security](https://pip.raspberrypi.com/categories/685-whitepapers-app-notes/documents/RP-004651-WP/Raspberry-Pi-4-Boot-Security.pdf)
- [Comparison of Mender, RAUC and SWUpdate (FOSDEM 2025)](https://fosdem.org/2025/events/attachments/fosdem-2025-6299-exploring-open-source-dual-a-b-update-solutions-for-embedded-linux/slides/236750/leon-anav_nHAgFc8.pdf)

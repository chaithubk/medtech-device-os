# Quick Start: Running MedTech Device OS

> **Goal:** Download and boot the latest MedTech Device OS release in QEMU in under 5 minutes.

---

## Prerequisites

- Ubuntu 22.04 (or compatible) — native, VM, or WSL2
- ~1 GB free disk space for the download
- No Docker and no clone required

### One-time setup (first use only)

```bash
sudo apt-get update
sudo apt-get install -y --no-install-recommends ca-certificates curl openssh-client qemu-system-arm qemu-efi-aarch64
ssh-keygen -t ed25519 -f ~/.ssh/id_medtech -C medtech@device   # key for the device, not for GitHub
```

In a clone, `bash scripts/setup-host-qemu-prereqs.sh` installs the same QEMU packages.

---

## Step 1: Download and boot the latest release

Without a clone, download the script once:

```bash
mkdir -p ~/medtech-device && cd ~/medtech-device
curl -fL --connect-timeout 15 --max-time 60 -H "Accept: application/vnd.github.raw" -o download-and-run-qemu.sh \
  https://api.github.com/repos/chaithubk/medtech-device-os/contents/scripts/download-and-run-qemu.sh
```

Then start the device:

```bash
cd ~/medtech-device
bash download-and-run-qemu.sh --repo chaithubk/medtech-device-os --memory 1024
```

In a clone, the script finds the repository itself:

```bash
bash scripts/download-and-run-qemu.sh --memory 1024
```

The script downloads the release, verifies its SHA256 checksums and boots QEMU with the device's serial console in this terminal.

It prints the SSH command and the dashboard address before it boots. The defaults are ports 2222 and 8080. If one is taken, the script uses the next free port and says so; use the printed port in the steps below. To choose the ports yourself, put `MEDTECH_UI_HOST_PORT=<port>` before the command or add `--ssh-port <port>`.

### Start it again

Run the same start command from the same folder. The script downloads a release only once and starts the same device, with its SSH key and data. When a newer release is out, it downloads that and starts a new device. To stay on one release, add `--release <tag>`.

To start over with a new device, add `--fresh`. This deletes the current device with its SSH key and data.

---

## Step 2: Add your SSH key on first boot

The boot stops on the serial console until you provide a public key. There is no default password.

1. In another terminal, run `cat ~/.ssh/id_medtech.pub` and copy the whole line.
2. In the serial console, press Enter, paste the line and press Enter again.
3. Sign in from the other terminal:

   ```bash
   ssh -i ~/.ssh/id_medtech -p 2222 medadmin@localhost
   ```

The console then shows `qemuarm64 login:`. Leave it: no user on the release image has a password, so every login there fails. The only account is `medadmin`, over SSH with your key. Keep the console open, because closing it stops the device.

The device keeps the key, so later runs do not ask again. A new device does. If SSH then reports a changed host key, run `ssh-keygen -R '[localhost]:2222'`.

Details and troubleshooting: [First-Boot SSH Key Provisioning](../guides/first-boot-setup.md).

---

## Step 3: Verify services

On the device:

```bash
systemctl is-active mosquitto medtech-vitals-publisher medtech-edge-analytics medtech-clinician-ui
```

Expected: `active` four times.

```bash
journalctl -u medtech-edge-analytics -f     # Ctrl+C to stop
```

Expected: a line such as `Prediction: risk=11.7% (LOW)` about every 10 seconds.

On the host, open the dashboard at the printed address, by default http://localhost:8080/, or check it with:

```bash
curl http://localhost:8080/healthz          # {"ok": true, "stream": "Connected", ...}
```

The release image has no `mosquitto_sub`, and its broker needs a login. To watch the MQTT topics directly, use the [dev image](../guides/dev-vs-release-image.md).

---

## Step 4: Exit QEMU

From the SSH session:
```bash
sudo shutdown -h now
```

Or press **Ctrl+A then X** in the QEMU terminal window. That is like pulling the plug, so prefer the shutdown.

---

## Common Options

### Run a specific release version

```bash
bash scripts/download-and-run-qemu.sh --release v1.2.3
```

### Increase VM memory

```bash
bash scripts/download-and-run-qemu.sh --memory 1024
```

### Free the disk space

The download and the device stay in `qemu-release/` in the folder you started from. Delete that folder when you are done.

---

## Transfer files into/out of the VM

### Copy a file into the VM:
```bash
scp -i ~/.ssh/id_medtech -P 2222 myfile.txt medadmin@localhost:/tmp/
```

### Copy a file out of the VM:
```bash
scp -i ~/.ssh/id_medtech -P 2222 medadmin@localhost:/var/log/syslog ./
```

---

## What's included in each release

Each GitHub Release contains:

| File | Description |
|---|---|
| `*-bundle.tar.gz` | Kernel image, root filesystem, optional DTB |
| `*-manifest.json` | Build metadata and per-file checksums |
| `SHA256SUMS` | Checksum file for integrity verification |

---

## Troubleshooting

**The script download stops with a timeout:**
→ Your network does not reach `api.github.com`, which the script also needs to find the release. Check with `curl -sSI --max-time 15 https://api.github.com`; a VPN, proxy or firewall is the usual cause

**SSH connection refused after boot:**
→ See [../guides/deployment-troubleshooting.md](../guides/deployment-troubleshooting.md)

**QEMU shows black screen / no output:**
→ Run the script without `--graphics`; the serial console then opens in the terminal

**Download fails with rate limit error:**
→ Wait for GitHub's hourly limit to reset; the script does not use a token

**"Missing required command: qemu-system-aarch64":**
→ Run `bash scripts/setup-host-qemu-prereqs.sh` first

---

## Next steps

- **Copy-paste commands** → [../reference/quick-reference.md](../reference/quick-reference.md)
- **Troubleshooting guide** → [../guides/deployment-troubleshooting.md](../guides/deployment-troubleshooting.md)
- **Build from source** → [quick-start-developer.md](quick-start-developer.md)
- **SSH key setup** → [../guides/ssh-provisioning.md](../guides/ssh-provisioning.md)

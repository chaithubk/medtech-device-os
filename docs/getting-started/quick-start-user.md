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

## What you will have open

| Window | What it is for |
|---|---|
| Terminal 1 (Ubuntu) | Runs the device. Keep it open: closing it switches the device off |
| Terminal 2 (Ubuntu) | SSH, for everything you do on the device |
| Browser (Windows or Linux) | The dashboard |

---

## Step 1: Start the device (terminal 1)

Download the script. You do this once:

```bash
mkdir -p ~/medtech-device && cd ~/medtech-device
curl -fL --connect-timeout 15 --max-time 60 -H "Accept: application/vnd.github.raw" -o download-and-run-qemu.sh \
  https://api.github.com/repos/chaithubk/medtech-device-os/contents/scripts/download-and-run-qemu.sh
```

Start the device. You do this every time:

```bash
cd ~/medtech-device
bash download-and-run-qemu.sh --repo chaithubk/medtech-device-os --memory 1024
```

In a clone, run `bash scripts/download-and-run-qemu.sh --memory 1024` instead.

The first run downloads and checks the release (about 77 MB). Before the device boots, the script prints the addresses to use in the next steps:

```text
SSH      : ssh -i ~/.ssh/id_medtech -p 2222 medadmin@localhost
Dashboard: http://localhost:8080/
```

**Use the addresses your script prints.** If port 2222 or 8080 is taken on your computer, the script uses the next free port, such as 8081.

---

## Step 2: Add your SSH key (first boot only)

1. In terminal 2, run `cat ~/.ssh/id_medtech.pub` and copy the whole line.
2. In terminal 1, press Enter when the device asks for the key, paste the line and press Enter again.

Terminal 1 then shows `qemuarm64 login:`. Do not log in there: no user has a password, so every login fails. You are done with terminal 1. Leave it open.

---

## Step 3: Sign in (terminal 2)

Run the SSH command that the script printed:

```bash
ssh -i ~/.ssh/id_medtech -p 2222 medadmin@localhost
```

The first time, SSH says that the authenticity of the host can't be established. That is expected for a new device. Type `yes`.

You are signed in when the prompt is `qemuarm64:~$`. Check the services:

```bash
systemctl is-active mosquitto medtech-vitals-publisher medtech-edge-analytics medtech-clinician-ui
```

Expected: `active` four times.

---

## Step 4: Open the dashboard (browser)

Open the dashboard address that the script printed, by default http://localhost:8080/. On WSL2, use your normal Windows browser.

If the page does not open, see [The dashboard does not open](#the-dashboard-does-not-open).

---

## Step 5: Switch the device off

In terminal 2, on the device:

```bash
sudo shutdown -h now
```

**Ctrl+A then X** in terminal 1 also stops it, but that is like pulling the plug.

### Start it again

Run the start command from step 1 in the same folder. The same device starts, with your key and its data, so you can skip step 2. When a newer release is out, the script downloads it and starts a new device, which asks for a key again.

---

## Common Options

The commands below are for a clone. Without one, leave out `scripts/` and add `--repo chaithubk/medtech-device-os`.

### Stay on one release

Add `--release <tag>`, for example `--release v2.6.0`.

### Start over with a new device

Add `--fresh`. This deletes the current device with its SSH key and data.

### Choose the ports

```bash
MEDTECH_UI_HOST_PORT=8081 bash scripts/download-and-run-qemu.sh --ssh-port 2223
```

### Watch the predictions

On the device:

```bash
journalctl -u medtech-edge-analytics -f     # Ctrl+C to stop
```

A line such as `Prediction: risk=11.7% (LOW)` appears about every 10 seconds. The release image has no `mosquitto_sub`, and its broker needs a login. To watch the MQTT topics directly, use the [dev image](../guides/dev-vs-release-image.md).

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

### The dashboard does not open

1. Compare the address in the browser with the `Dashboard:` line in terminal 1. It starts with `http`, not `https`.
2. In an Ubuntu terminal, not on the device, ask the dashboard directly. Use the printed port:

   ```bash
   curl -m 10 http://localhost:8080/healthz          # {"ok": true, "stream": "Connected", ...}
   ```

   - **It answers `"ok": true`:** the device works. Refresh the page with Ctrl+F5, in case another program used that address before. On WSL2, see [the browser on Windows cannot reach the device](../guides/deployment-troubleshooting.md#windows-cannot-reach-the-device).
   - **It does not answer:** check that terminal 1 is still open, and that the services in step 3 are `active`.

### Sign-in and boot

**`Permission denied (publickey)`:**
→ The key on the device is not `~/.ssh/id_medtech.pub`. Start with `--fresh` and add the key again

**`REMOTE HOST IDENTIFICATION HAS CHANGED`:**
→ You started a new device on the same port. Run `ssh-keygen -R '[localhost]:2222'` with your port and sign in again

**The key prompt needs more explanation:**
→ See [First-Boot SSH Key Provisioning](../guides/first-boot-setup.md)

**SSH connection refused after boot:**
→ See [../guides/deployment-troubleshooting.md](../guides/deployment-troubleshooting.md)

**QEMU shows black screen / no output:**
→ Run the script without `--graphics`; the serial console then opens in the terminal

### Download

**The script download stops with a timeout:**
→ Your network does not reach `api.github.com`, which the script also needs to find the release. Check with `curl -sSI --max-time 15 https://api.github.com`; a VPN, proxy or firewall is the usual cause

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

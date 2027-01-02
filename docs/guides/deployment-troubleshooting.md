# Deployment Troubleshooting Guide

Common issues and solutions when running MedTech Device OS in QEMU.

---

## Table of Contents

- [SSH connection refused](#ssh-connection-refused)
- [SSH hangs / times out](#ssh-hangs--times-out)
- [QEMU shows black screen / no output](#qemu-shows-black-screen--no-output)
- [QEMU appears frozen](#qemu-appears-frozen)
- [Download failures](#download-failures)
- [Checksum verification failed](#checksum-verification-failed)
- [SCP file transfer issues](#scp-file-transfer-issues)
- [Services not running](#services-not-running)
- [MQTT data not flowing](#mqtt-data-not-flowing)
- [Port 2222 already in use](#port-2222-already-in-use)
- [WSL2 specific issues](#wsl2-specific-issues)

---

## SSH connection refused

**Symptom:**
```
ssh: connect to host localhost port 2222: Connection refused
```

**Cause:** The SSH daemon inside the VM has not started yet. This is normal for
the first 20–40 seconds after boot.

**Solutions:**

1. **Use the automatic SSH wait** (default behavior since Milestone 2):
   ```bash
   bash scripts/download-and-run-qemu.sh
   # The script now waits up to 60 seconds for SSH automatically
   ```

2. **Wait and retry manually:**
   ```bash
   # Wait 30 seconds then try
   sleep 30 && ssh -p 2222 medadmin@localhost
   ```

3. **Use the console instead** to log in directly while SSH starts:
   ```bash
   # The default mode (no flags) attaches the serial console to your terminal:
   bash scripts/download-and-run-qemu.sh
   ```

4. **Check if QEMU is actually running:**
   ```bash
   pgrep -l qemu-system
   ```

---

## SSH authentication failure (`Permission denied`)

**Symptom:**
```
ssh -p 2222 medadmin@localhost
medadmin@localhost: Permission denied (publickey).
```

**Cause:** The image enforces key-only SSH. Root login and password
authentication are intentionally disabled by policy.

**Fix:** Provision your SSH public key at build time and rebuild.

1. Set a public key in `yocto/build/conf/local.conf`:
   ```bash
   MEDTECH_ADMIN_AUTHORIZED_KEY = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAA... you@example.com"
   ```
2. Rebuild:
   ```bash
   bitbake -c cleansstate core-image-medtech
   bitbake core-image-medtech
   ```
3. Reboot QEMU and connect with your private key:
   ```bash
   ssh -i ~/.ssh/id_ed25519 -p 2222 medadmin@localhost
   ```

**Background — SSH policy in the image:**

The image uses a production-oriented SSH configuration:

| Setting | Value | Rationale |
|---|---|---|
| `PermitRootLogin` | `no` | Prevent direct root SSH access |
| `PasswordAuthentication` | `no` | Eliminate shared/static password risk |
| `PubkeyAuthentication` | `yes` | Standard for managed access |
| `UsePAM` | `yes` | Keep PAM/account controls active |

This policy aligns with standard production hardening and also works for local
QEMU workflows.

---

## SSH hangs / times out

**Symptom:** SSH command hangs without connecting or timing out quickly.

**Cause:** Could be a host firewall rule, network issue, or QEMU networking problem.

**Solutions:**

1. **Check QEMU is listening on port 2222:**
   ```bash
   ss -tlnp | grep 2222
   # Should show: 127.0.0.1:2222
   ```

2. **Check for host firewall blocking loopback:**
   ```bash
   sudo ufw status
   # If active, allow loopback:
   sudo ufw allow from 127.0.0.1
   ```

3. **Try with verbose SSH output:**
   ```bash
   ssh -v -p 2222 medadmin@localhost
   ```

4. **Restart with more memory:**
   ```bash
   bash scripts/download-and-run-qemu.sh --memory 512
   ```

---

## QEMU shows black screen / no output

**Symptom:** After running the script, you see a blank terminal with no messages.

**Cause:** QEMU launched in nographic (headless) mode. The OS is booting but
the serial console output appears in the same terminal.

**Solutions:**

1. **Just wait:** The boot process takes 20–60 seconds. Output will appear.

2. **Press Enter** to trigger a login prompt if the console appears stuck.

3. **Check for QEMU errors in the terminal output** — look for lines starting
   with `qemu-system-aarch64:` which indicate hardware configuration problems.

---

## QEMU appears frozen

**Symptom:** No response to keyboard input, SSH not connecting, boot appears stuck.

**Possible causes:**
- Low memory causing excessive swapping
- Kernel crash
- Filesystem corruption in the image

**Solutions:**

1. **Kill and restart with more memory:**
   ```bash
   pkill -f qemu-system-aarch64
   bash scripts/download-and-run-qemu.sh --memory 512
   ```

2. **Check host memory:**
   ```bash
   free -h
   ```

3. **Exit QEMU forcefully:**
   ```
   Press Ctrl+A then X
   ```

4. **Re-download the release** (image may be corrupted):
   ```bash
   rm -rf ./qemu-release
   bash scripts/download-and-run-qemu.sh
   ```

---

## Download failures

### API rate limit exceeded

**Symptom:**
```
Error: Could not fetch release metadata
```
Or a JSON response with `"message": "API rate limit exceeded"`.

**Solution:**
```bash
# Generate a GitHub token at: https://github.com/settings/tokens
export GITHUB_TOKEN=ghp_your_token_here
bash scripts/download-and-run-qemu.sh
```

Or install the GitHub CLI for automatic authentication:
```bash
gh auth login
bash scripts/download-and-run-qemu.sh
```

### Network error during download

**Symptom:** `curl: (28) Operation timed out`

**Solution:**
```bash
# Retry; a partial download fails the checksum and is fetched again
bash scripts/download-and-run-qemu.sh
```

### No bundle.tar.gz in release

**Symptom:**
```
Error: No bundle.tar.gz asset found in release 'latest'
```

**Cause:** The latest CI run may not have produced a release, or there may not
be any releases yet.

**Solution:**
```bash
# Check available releases at:
# https://github.com/<owner>/<repo>/releases

# Try specifying a known release tag
bash scripts/download-and-run-qemu.sh --release v1.0.0
```

---

## Checksum verification failed

**Symptom:**
```
sha256sum: WARNING: 1 computed checksum did NOT match
```

**Cause:** The downloaded file is corrupted (network issue, partial download).

**Solution:**
```bash
# Remove the work directory and re-download
rm -rf ./qemu-release
bash scripts/download-and-run-qemu.sh
```

---

## SCP file transfer issues

### Permission denied when copying files

**Solution:** Use the managed admin account with your provisioned key:

```bash
# Copy a file in
scp -P 2222 myfile.txt medadmin@localhost:/tmp/

# Copy a file out
scp -P 2222 medadmin@localhost:/var/log/syslog ./
```

### SCP with host key verification error

**Symptom:** `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!`

**Cause:** You booted a different release — the host key changed.

**Solution:**
```bash
# Remove the stale key
ssh-keygen -R "[localhost]:2222"
ssh -p 2222 medadmin@localhost
```

### Large file transfers are slow

QEMU uses user-mode networking with a 10 Mbps simulated link. For large
transfers, consider:

```bash
# Copy multiple files at once with tar over SSH
tar czf - /path/to/files | ssh -p 2222 medadmin@localhost 'tar xzf - -C /tmp'
```

---

## Services not running

**Symptom:** `systemctl status medtech-vitals-publisher` shows `failed` or `inactive`.

**Diagnosis:**
```bash
# Check service status
systemctl status medtech-vitals-publisher

# View service logs
journalctl -u medtech-vitals-publisher -n 50

# Check for dependency failures
systemctl list-dependencies medtech-vitals-publisher
```

**Common causes:**

1. **mosquitto not started** — services depend on it:
   ```bash
   systemctl start mosquitto
   systemctl start medtech-vitals-publisher
   ```

2. **Missing Python module:**
   ```bash
   journalctl -u medtech-vitals-publisher | grep "ModuleNotFoundError"
   ```

3. **Restart all services:**
   ```bash
   systemctl restart mosquitto
   systemctl restart medtech-vitals-publisher
   systemctl restart medtech-edge-analytics
   systemctl restart medtech-clinician-ui
   ```

---

## MQTT data not flowing

**Symptom:** `mosquitto_sub -t "medtech/#" -v` shows no output.

**Diagnosis:**
```bash
# Check broker is running
systemctl status mosquitto

# Check publisher is running and sending
systemctl status medtech-vitals-publisher
journalctl -u medtech-vitals-publisher -f

# Publish a test message
mosquitto_pub -t "test/ping" -m "hello"
mosquitto_sub -t "test/#" -v
```

**Wait time:** The vitals publisher sends data every 10 seconds — wait at least
15 seconds before concluding there is no data.

---

## Port 2222 or 8080 already in use

`download-and-run-qemu.sh` and `run-qemu.sh` use the next free port when a default is
taken and print the ports they use. They stop only when a port you chose is taken:

```
Host port 8080 (dashboard) is already in use. Choose another with MEDTECH_UI_HOST_PORT=<port>
```

To choose both ports:

```bash
MEDTECH_UI_HOST_PORT=8081 bash scripts/download-and-run-qemu.sh --ssh-port 2223
```

To see what holds a port:

```bash
docker ps --filter publish=8080
sudo ss -ltnp 'sport = :8080'
```

---

## WSL2 specific issues

### Windows cannot reach the device

A browser on Windows reaches the dashboard in three steps:

```text
Windows localhost:8080  →  WSL2 localhost:8080  →  QEMU  →  device port 8080
```

The first port is the one the script prints, for example 8081 when 8080 is taken. The device
port is always 8080. SSH works the same way, from port 2222 to device port 22.

WSL2 does the first step by itself. If `curl http://localhost:8080/healthz` answers in Ubuntu
but the page does not open on Windows:

1. Open http://127.0.0.1:8080/ with the printed port.
2. Check that `%UserProfile%\.wslconfig` does not contain `localhostForwarding=false`.
3. Shut the device down, run `wsl --shutdown` in PowerShell and start again. This stops
   everything that runs in WSL, including Docker containers.

### QEMU crashes immediately in WSL2

WSL2 may not support hardware virtualization for nested VMs. Run with software
emulation only (no KVM):
```bash
# The default script already uses software emulation (no -enable-kvm flag)
bash scripts/download-and-run-qemu.sh
```

---

## Getting more help

1. Check the [Quick Reference](../reference/quick-reference.md) for copy-paste commands.
2. Open an issue at the GitHub repository with:
   - Your OS and WSL version (if applicable)
   - The full error message
   - Output of `bash scripts/download-and-run-qemu.sh --dry-run`

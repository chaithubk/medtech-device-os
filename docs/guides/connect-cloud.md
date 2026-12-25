# Connect the device to the cloud

Sends the device's vitals, sepsis predictions and alarm events to medtech-telemetry-cloud, with QEMU and the
cloud containers on the same machine. Off by default. Design: [ADR-008](../adr/ADR-008-cloud-bridge.md).

You need SSH access to the device ([first boot setup](first-boot-setup.md)) and a
medtech-telemetry-cloud checkout next to this one.

```bash
# 1. Cloud: start it in device mode. The first run creates device-access/.
(cd ../medtech-telemetry-cloud && scripts/deploy.sh --device)

# 2. Device: boot the image, in another terminal
bash scripts/run-qemu.sh

# 3. Give the device its cloud login (dev image: add --user root)
bash scripts/connect-cloud.sh ../medtech-telemetry-cloud/device-access/device --key ~/.ssh/id_medtech
```

Then compare the patient and values on http://localhost:3000 (cloud) and
http://localhost:8080 (bedside). The connection survives a reboot of the device.

The cloud keeps the alarm events as a history. Alarms are still raised and acknowledged on the
device only. This needs medtech-telemetry-cloud 3.0.0 or later. A device that was connected
before the image forwarded alarm events needs step 3 again.

Run QEMU on the machine that runs the containers, not inside the dev container: the device
reaches the cloud as `10.0.2.2`, which is the loopback of whatever runs QEMU.

## On the device

```bash
sudo medtech-cloud status                 # connected | connecting | off
sudo journalctl -u medtech-cloud-bridge
sudo medtech-cloud disconnect             # stops sending and deletes the login
```

`connect-cloud.sh --disconnect` does the last one from the host.

## If it stays on "connecting"

| Log on the device | Cause |
|---|---|
| `Connection refused` | The cloud is not running, or was deployed without `--device` |
| `not authorised` | The login was replaced: run `connect-cloud.sh` again |
| `certificate verify failed` | The certificate was replaced, or the device clock is wrong |

If SSH reports a changed host key after you boot a new image, run
`ssh-keygen -R '[127.0.0.1]:2222'` and try again.

While the cloud is away, readings wait on the device and arrive later. The bedside dashboard
does not depend on the connection.

## Test

`scripts/e2e-qemu.sh --cloud <medtech-telemetry-cloud>` boots a bundle, connects it and checks
the readings, the cloud dashboard, an outage and the alarm history. CI runs it as **Device to cloud** on every image build.

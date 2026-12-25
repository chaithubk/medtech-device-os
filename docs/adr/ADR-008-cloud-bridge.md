# ADR-008 — Separate one-way bridge from the device to the cloud

| Field | Value |
|---|---|
| **ADR ID** | ADR-008 |
| **Title** | Send device telemetry to the cloud through a second broker process |
| **Status** | Proposed |
| **Date** | 2026-12-23 |
| **Deciders** | Platform architecture (Kris) |
| **Affected Repos** | `medtech-device-os` (primary), `medtech-telemetry-cloud` (`scripts/deploy.sh --device`) |

---

## Context

The device broker listens on loopback only, needs a login and enforces one writer per
topic (`medtech.acl`). medtech-telemetry-cloud needs the vitals, predictions and alarm
events. Opening the device broker to the network would undo that, so the device has to send.

mosquitto can bridge to another broker from its own configuration. Two properties rule
that out for the broker the bedside display depends on:

- **mosquitto skips the ACL for its own bridges.** With an `out`-only bridge in the
  device broker, a test cloud broker that sent an unrequested message on
  `medtech/vitals/latest` had it delivered to the clinician UI account.
- Connecting, disconnecting or a broken certificate file would restart or stop the
  broker that the bedside display needs.

## Decision

`medtech-cloud-bridge.service` runs a second instance of the mosquitto binary already in
the image, with no network listener and two connections:

- **in** from the device broker, as the account `cloud-bridge`, which may read
  `medtech/vitals/latest`, `medtech/predictions/sepsis` and `medtech/alarms/events`
  and write nothing;
- **out** to the cloud broker over TLS with a login. The device trusts exactly the
  certificate it was given.

It is off until `medtech-cloud connect` writes its configuration. The cloud creates the
login; `scripts/connect-cloud.sh` copies it to the device over SSH. Nothing is baked into
the image. Topics and payloads are unchanged, so the contract is too.

## Consequences

- A cloud broker that is down, slow or compromised cannot change what the bedside shows.
  `scripts/test-cloud-bridge.sh` checks this in CI with a rogue cloud broker.
- Readings wait in the bridge's memory while the cloud is away (10,000 messages, about 14
  hours) and are lost if the device restarts in that time.
- The cloud holds one device login. Several devices need a topic or login per device,
  which is a contract decision for later.
- `CLOUD_ADDRESS` is an IPv4 address; in QEMU, `10.0.2.2` is the host.
- This is the only MedTech service that may open connections off the device.

## Alternatives rejected

- **Bridge in the device broker:** see Context.
- **Open the device broker to the cloud:** removes the loopback-only guarantee that
  `tests/e2e/qemu_smoke.py --broker device-only` checks.
- **A new Python forwarder:** more code to own for what the shipped binary already does.

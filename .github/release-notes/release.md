## MedTech Device OS {{VERSION}}

| Field | Value |
|---|---|
| Version | `{{VERSION}}` ({{CHANNEL}}) |
| Image | `{{IMAGE}}` for `{{MACHINE}}` |
| Base | Yocto Project {{YOCTO_VERSION}} ({{YOCTO_CODENAME}} LTS), Poky `{{POKY_REV}}` |
| Commit | [`{{SHORT_SHA}}`]({{REPO_URL}}/commit/{{COMMIT}}) |
| Released by | @{{APPROVER}} |

On the device, `/usr/lib/os-release` reports `IMAGE_VERSION={{VERSION}}` and `BUILD_ID={{SHORT_SHA}}`.

---

## Quick start

1. One-time host setup:

   ```bash
   bash scripts/setup-host-qemu-prereqs.sh
   ```

2. Download, verify and boot this release:

   ```bash
   bash scripts/download-and-run-qemu.sh --release {{TAG}}
   ```

3. Open the clinician dashboard at <http://localhost:8080/>.

---

{{CHANGELOG}}

---

{{EVIDENCE}}

---

## Assets

| Asset | Contents |
|---|---|
| `{{BASE}}-bundle.tar.gz` | rootfs ext4, kernel, dtb, SBOM, metadata |
| `{{BASE}}-manifest.json` | build commit, contract pin, per-file sha256 |
| `{{BASE}}.spdx.tar.zst` | SPDX 2.2 SBOM (`create-spdx`) |
| `{{BASE}}-e2e-evidence.png` / `.html` | what was tested and every E2E result |
| `SHA256SUMS` | checksums of all assets |

Verify:

```bash
sha256sum -c SHA256SUMS
gh attestation verify {{BASE}}-bundle.tar.gz --repo {{REPO}}
```

---

## Security

- No SSH key is baked into the image. `medadmin` gets a key through first-boot provisioning on the serial console.
- Root login and SSH password authentication are disabled.
- The MQTT broker accepts connections from the device only.

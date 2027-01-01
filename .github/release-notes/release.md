## MedTech Device OS {{VERSION}}

| Field | Value |
|---|---|
| Version | `{{VERSION}}` ({{CHANNEL}}) |
| Images | `{{IMAGE}}` for `{{MACHINE}}` (tested) and Raspberry Pi 4 (built, not yet tested on a board) |
| Base | Yocto Project {{YOCTO_VERSION}} ({{YOCTO_CODENAME}} LTS), Poky `{{POKY_REV}}` |
| Commit | [`{{SHORT_SHA}}`]({{REPO_URL}}/commit/{{COMMIT}}) |
| Released by | @{{APPROVER}} |

On the device, `/usr/lib/os-release` reports `IMAGE_VERSION={{VERSION}}` and `BUILD_ID={{SHORT_SHA}}`.

> Alarms are visual only, with no sound. Educational demo, not for clinical use.
>
> All vitals on the device are synthetic. The sepsis model is trained offline on public, de-identified patient records. Contains information from [Early Prediction of Sepsis from Clinical Data: The PhysioNet/Computing in Cardiology Challenge 2019](https://physionet.org/content/challenge-2019/1.0.0/), which is made available under the [Open Database License (ODbL)](https://opendatacommons.org/licenses/odbl/1-0/). [Terms and full credit](https://github.com/chaithubk/medtech-edge-analytics/blob/main/docs/real-patient-evaluation.md#data-terms-and-credit).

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

3. Open the clinician dashboard at the address the script prints, by default <http://localhost:8080/>.

---

{{CHANGELOG}}

---

{{EVIDENCE}}

These results are from QEMU. The Raspberry Pi 4 image has the same services and versions, but has not been started on a board.

---

## Raspberry Pi 4

Write the image to an SD card. This erases the card, so check the device name first:

```bash
sudo bmaptool copy {{PI_BASE}}.wic.gz /dev/sdX
```

First login needs a serial cable on GPIO 14 and 15 (115200 baud). The boot firmware may be used on Raspberry Pi devices only; its licence is in `LICENCE.broadcom` on the boot partition.

---

## Assets

| Asset | Contents |
|---|---|
| `{{BASE}}-bundle.tar.gz` | rootfs ext4, kernel, dtb, SBOM, metadata |
| `{{BASE}}-manifest.json` | build commit, contract pin, per-file sha256 |
| `{{BASE}}.spdx.tar.zst` | SPDX 2.2 SBOM (`create-spdx`) |
| `{{BASE}}-e2e-evidence.png` / `.html` | what was tested and every E2E result |
| `{{PI_BASE}}.wic.gz` / `.wic.bmap` | Raspberry Pi 4 SD card image and its block map |
| `{{PI_BASE}}.manifest` | packages in the Raspberry Pi image |
| `{{PI_BASE}}.spdx.tar.zst` | SPDX 2.2 SBOM of the Raspberry Pi image, without the boot firmware |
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

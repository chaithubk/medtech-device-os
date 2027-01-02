# MedTech Device OS

> **Disclaimer.** Educational project for learning and practising systems engineering, built on public specifications (HL7 FHIR, MQTT, SPDX), open-source tools (Yocto, Synthea) and alarm concepts informed by IEC 60601-1-8. All vitals on the device are synthetic. The sepsis model in the image is trained offline on [public, de-identified patient records](https://github.com/chaithubk/medtech-edge-analytics/blob/main/docs/real-patient-evaluation.md). No conformity with any standard is claimed. Not a clinical device.

Yocto (scarthgap 5.0 LTS) image for the MedTech reference device. `core-image-medtech`
runs the vitals publisher, edge analytics, clinician dashboard and a device-local
Mosquitto broker under systemd. Target: QEMU arm64 today, Raspberry Pi 4 in Stage 2.

```text
vitals-publisher ──medtech/vitals/latest──► mosquitto ──► edge-analytics
                                               │            │ medtech/predictions/sepsis
                                               ▼            ▼
                                        clinician-ui (dashboard on :8080)
```

Every image build produces an SPDX 2.2 SBOM, boots in QEMU and passes an end-to-end
check of the services and the dashboard before it can be released.

## Run a release

No build and no Docker needed.

```bash
bash scripts/setup-host-qemu-prereqs.sh          # one-time: QEMU and tools
bash scripts/download-and-run-qemu.sh            # latest release; --release <tag> for another
```

Open the dashboard at the address the script prints, by default http://localhost:8080/.
On first boot the serial console asks for
an SSH public key for `medadmin`; see [First boot setup](docs/guides/first-boot-setup.md).

## Build from source

Open the repository in the VS Code dev container, then:

```bash
bitbake core-image-medtech          # release image: key-only SSH as medadmin
bitbake core-image-medtech-dev      # dev image: root, no password, console and SSH
bash scripts/run-qemu.sh            # boots the dev image if built, else the release image
ssh -p 2222 root@127.0.0.1          # dev image (release image: medadmin, key from first boot)
```

The dev image is for local QEMU work only. It is never packaged or released. See
[Dev and release image](docs/guides/dev-vs-release-image.md).

Layer revisions are pinned in [`yocto/layers.lock`](yocto/layers.lock). Details:
[developer quick start](docs/getting-started/quick-start-developer.md) and
[build guide](docs/guides/build-guide.md).

## CI/CD and releases

- **CI:** `ci.yml` on every PR and push to `main`. The required check is `CI Status`.
  Image changes build the image and run the QEMU E2E check. See [CI/CD](docs/maintainers/ci-cd.md).
- **Release:** Actions → Release, one click with environment approval. See
  [RELEASING.md](RELEASING.md) and the [versioning policy](docs/maintainers/release-process.md).
- **Design decisions:** [ADR-006 CI/CD and release pipeline](docs/adr/ADR-006-cicd-release-pipeline.md).

## Documentation

| Need | Go to |
|---|---|
| Commands (services, MQTT, image metadata) | [Quick reference](docs/reference/quick-reference.md) |
| Services, data flow, systemd order | [Architecture reference](docs/reference/architecture-reference.md) |
| Layer layout | [Layer structure](docs/reference/layer-structure.md) |
| SBOM and compliance | [SBOM strategy](docs/guides/sbom-strategy.md), [ADR-005](docs/adr/ADR-005-spdx-sbom.md) |
| SSH and troubleshooting | [SSH provisioning](docs/guides/ssh-provisioning.md), [deployment troubleshooting](docs/guides/deployment-troubleshooting.md) |
| Testing | [TESTING.md](TESTING.md) |
| Everything else | [Documentation index](docs/index.md) |

## License

Apache-2.0. See [LICENSE](LICENSE).

Sepsis model training data: contains information from [Early Prediction of Sepsis from Clinical Data: The PhysioNet/Computing in Cardiology Challenge 2019](https://physionet.org/content/challenge-2019/1.0.0/), which is made available under the [Open Database License (ODbL)](https://opendatacommons.org/licenses/odbl/1-0/). [Terms and full credit](https://github.com/chaithubk/medtech-edge-analytics/blob/main/docs/real-patient-evaluation.md#data-terms-and-credit).

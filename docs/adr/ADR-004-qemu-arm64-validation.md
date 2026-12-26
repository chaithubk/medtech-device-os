# ADR-004 — Selection of QEMU ARM64 for Initial Software Validation

| Field | Value |
|---|---|
| **ADR ID** | ADR-004 |
| **Title** | Selection of QEMU ARM64 for Initial Software Validation Before Raspberry Pi 4 Hardware |
| **Status** | Accepted |
| **Date** | 2026-05-13 |
| **Deciders** | MedTech R&D, Systems Architect, Hardware Lead |
| **Affected Repos** | `medtech-device-os` |
| **Amended** | 2026-12-20: the on-device inference runtime is LiteRT ([ADR-007](ADR-007-litert-device-runtime.md)) |
| **Amended** | 2026-12-25: the target board is the Raspberry Pi 4, a board anyone can buy. The decision to validate on QEMU first is unchanged |

---

## Context

The MedTech device OS is being built for deployment on a **Raspberry Pi 4** — ARM64 hardware with a quad-core Cortex-A72 processor and no NPU. The Yocto build system (`meta-medtech`) produces an ARM64 Linux image.

A fundamental program sequencing question arose early in the project:

> **Should software stack development, CI/CD pipeline construction, and design verification testing proceed on a physical Raspberry Pi 4 from day one?**

Two options were evaluated:

### Option A: Physical Hardware Development from Day One

Buy Raspberry Pi 4 boards as the primary development and CI target. All Yocto builds, service integration, and inference latency tests run on real hardware.

### Option B: QEMU ARM64 Emulation for Initial Validation, Physical Hardware Later

Use QEMU's `virt` machine with ARM64 CPU emulation as the primary CI and early validation target. Migrate to a physical Raspberry Pi 4 in a subsequent phase when the software stack is stable.

---

## Decision

**QEMU ARM64 emulation (Option B) is selected for the initial validation phase.**

The Yocto image is built for `MACHINE = "qemuarm64"`, and CI validation runs boot and service integration tests using `runqemu`. All core software functionality — service startup, MQTT communication, LiteRT inference, systemd unit management, read-only rootfs — is validated in QEMU before any physical hardware is required.

The transition to the Raspberry Pi 4 is explicitly planned for a subsequent program phase and is tracked as a milestone in the device OS roadmap.

---

## Rationale

### 1. De-Risk the Software Stack Before Hardware Commitment

Physical hardware introduces a second variable — board bring-up, BSP driver stability, hardware defects — on top of the software stack complexity. Attempting to debug a LiteRT inference latency regression on hardware while simultaneously troubleshooting a UART driver issue is a productivity and schedule risk.

QEMU allows the software team to develop, test, and validate the full application stack — vitals publisher, edge analytics, clinician UI, systemd units, read-only rootfs — completely independently of hardware availability and BSP maturity.

### 2. CI/CD Velocity

A scalable, automated CI pipeline is a program-level competitive advantage. Every merge to the device OS repository runs a full build and QEMU boot test in under 90 seconds. This would be impossible to replicate at scale with a shared physical hardware farm in the early phase — provisioning, flashing, and managing physical boards in CI requires infrastructure investment that is not justified until the software stack is stable.

QEMU provides a **GitHub Actions-compatible, ephemeral, reproducible emulation environment** at zero hardware cost. This enables:
- Branch-level integration testing
- Per-commit boot regression detection
- Parallel CI execution across multiple virtual boards

### 3. Instruction Set Architectural Fidelity

QEMU ARM64 emulates the ARMv8-A instruction set, which the Raspberry Pi 4 Cortex-A72 cores also implement. This means:
- The same source and recipes run in QEMU and on hardware. The Pi image is built with its own CPU settings, because the Pi 4 lacks the optional ARMv8 crypto instructions
- LiteRT inference produces identical numerical outputs
- Yocto image configuration (rootfs layout, systemd unit behavior, read-only enforcement) is validated correctly
- The only gap is hardware-specific peripherals (MIPI-DSI display, I2C sensors) — none of which are in scope for the current validation phase

### 4. Program Cost and Resource Optimization

Physical hardware development from day one requires:
- Buying a board for each parallel CI job
- Time to get the image running on the board
- Physical infrastructure (test rack, power, cables, KVM switches)
- Board failure and replacement logistics

QEMU eliminates all of these costs during the initial software validation phase, deferring hardware investment to the point where it provides maximum value — when the software stack is proven and hardware-specific peripheral integration begins.

### 5. Regulatory Benefit: Reproducible Design Verification Evidence

Reproducible, traceable integration testing is a practice this project borrows from IEC 62304. QEMU gives the same emulated test environment across every CI run, every runner, and every point in time. Physical hardware test results can vary due to hardware drift, thermal conditions, or board-to-board variation.

QEMU-based design verification evidence is:
- Fully reproducible: same inputs always produce same outputs
- Traceable: CI run logs are stored with the GitHub Actions run record
- Archivable: QEMU boot logs are artifacts attached to every release

---

## Consequences

### Positive

- Software team can develop and validate the full stack without hardware availability
- CI pipeline runs at GitHub Actions scale (parallel, ephemeral, zero hardware cost)
- Reproducible, archivable integration test results
- No hardware procurement risk on the critical path
- QEMU `virt` machine boot provides clean separation of software and hardware concerns

### Negative

- QEMU does not emulate Raspberry Pi 4 peripherals (I2C, MIPI-DSI)
- QEMU ARM64 CPU performance is approximately 5–10× slower than physical ARM64 hardware — LiteRT latency benchmarks on QEMU are not representative of production hardware performance
- Real-world memory and storage throughput characteristics differ from a physical SD card and LPDDR4 memory

### Neutral

- Hardware-specific validation (display, sensor drivers) is explicitly deferred to the hardware phase
- The Yocto image configuration uses `MACHINE = "qemuarm64"` in CI; `medtech-raspberrypi4-64` builds the Raspberry Pi 4 image on request

---

## QEMU Validation Scope vs. Hardware Validation Scope

| Validation Area | QEMU ARM64 | Physical Raspberry Pi 4 |
|---|---|---|
| Yocto image boot | ✅ | ✅ |
| systemd service startup | ✅ | ✅ |
| MQTT broker + publisher | ✅ | ✅ |
| LiteRT inference (correctness) | ✅ | ✅ |
| Read-only rootfs enforcement | ✅ | ✅ |
| SBOM generation | ✅ | ✅ |
| LiteRT inference latency (< 100 ms) | ⚠️ (QEMU is slower; not representative) | ✅ (project target) |
| Display / MIPI-DSI | ❌ | ✅ (future phase) |
| I2C hardware sensor input | ❌ | ✅ (future phase) |

---

## Alternatives Considered

| Alternative | Reason Rejected |
|---|---|
| Physical board from day one | Board support adds risk early; CI scalability cost; hardware failure disrupts development |
| x86_64 Docker simulation only | Does not validate ARM64 instruction set compatibility; SIMD/NEON LiteRT paths untested; not valid design verification evidence for ARM64 device |
| Cross-compilation testing only (no emulation) | Does not validate runtime behavior; systemd unit management, rootfs layout, and service communication cannot be tested without a running OS |

---

## Standards References

These standards and guidance documents are learning references. The concepts are described in our own words. The project is not a medical device, makes no regulatory submission and claims no conformity.

| Standard | Relationship to This Decision |
|---|---|
| **IEC 62304:2015 §5.6** | Informs the integration testing practice. This ADR records the test environment and the gaps between QEMU and hardware. |
| **ISO 14971:2019 (verification of risk control measures)** | QEMU CI provides a reproducible verification environment for risk controls (e.g., "service restarts within 30 seconds after crash"). |
| **IEC 60601-1-8 (Ed. 2.2, 2006+AMD1:2012+AMD2:2020)** | Clause 6.4 is titled "Disclosure of delays". The < 100 ms inference latency is a project target, not a value from the standard. QEMU timings do not represent hardware, so the target is checked on the Raspberry Pi 4. |
| **FDA Software Premarket Guidance (2023)** | Informs the habit of recording which tests run on QEMU and which wait for hardware. |

---

## Review Date

This decision expires and must be revisited when:
- The image boots on a Raspberry Pi 4
- Measured inference latency on physical hardware is needed before stating the alarm delay
- The target changes to a board with an NPU

At that milestone, this ADR transitions from "Accepted" to "Superseded" and a new ADR documents the hardware validation strategy.

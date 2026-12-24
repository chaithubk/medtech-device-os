# ADR-005 — Adoption of SPDX 2.2 for Software Bill of Materials (SBOM)

| Field | Value |
|---|---|
| **ADR ID** | ADR-005 |
| **Title** | Adoption of SPDX 2.2 for Software Bill of Materials (SBOM) |
| **Status** | Accepted |
| **Date** | 2026-05-13 |
| **Deciders** | MedTech R&D, Regulatory Affairs, Systems Architect |
| **Affected Repos** | `medtech-device-os` (primary), all repos (supply chain visibility) |

---

## Context

A **Software Bill of Materials (SBOM)** is a formal, machine-readable inventory of every software component included in a shipped product — including open-source packages, commercial libraries, and first-party components — along with their versions, licenses, and known vulnerability status.

Medical device makers are expected to provide an SBOM. This educational project generates one to learn the practice. Three drivers shaped it:

1. **FDA Cybersecurity Premarket Guidance (2023 edition, since revised)**: Asks makers of connected devices for a machine-readable SBOM.
2. **Executive Order 14028 (May 2021)**: Requires all software sold to US federal entities (including VA hospitals, DoD medical facilities) to include an SBOM.
3. **Supply Chain Risk Management (SCRM)**: A device running a library with a known CVE — undetected because no SBOM was maintained — is a safety and security risk.

Two SBOM standard formats were considered:

### Option A: SPDX (Software Package Data Exchange)

SPDX is an ISO/IEC 5962:2021 standard maintained by the Linux Foundation. SPDX 2.2 (the current production version at design time) defines a structured format for package identity, licensing, relationships, and file hashes. It is natively supported by:
- `bitbake -c create-spdx` (Yocto's built-in SBOM generation)
- GitHub Dependency Review
- NIST's SBOM tools (sbom-tool, ntia-conformance-checker)

### Option B: CycloneDX

CycloneDX is an OWASP-maintained SBOM standard with strong tooling in the Java/npm/Python ecosystem. It supports vulnerability enrichment via VEX (Vulnerability Exploitability eXchange) natively.

---

## Decision

**SPDX 2.2 is selected as the SBOM standard for the MedTech device OS.**

SBOM generation is automated via `bitbake -c create-spdx <image>` in the Yocto release build pipeline. The resulting SPDX 2.2 JSON artifact is attached to every GitHub Release as a release asset.

---

## Rationale

### 1. Format Choice

SPDX and CycloneDX are both widely used SBOM formats. SPDX is the **native output format of the Yocto build system via `create-spdx`**, making it zero-cost to generate as part of the existing BitBake pipeline.

Selecting SPDX means the SBOM is generated automatically and completely by the build system — not manually curated by an engineer. Manual SBOM maintenance is error-prone and easily incomplete.

### 2. Yocto Native Integration (Zero Additional Tooling)

The Yocto Project's `meta-spdxscanner` layer and the `create-spdx` BitBake class generate a complete SPDX 2.2 document that includes:
- Every installed package (recipe name, version, license, source URL)
- Package-to-package dependency relationships
- File-level checksums (SHA1/SHA256) for all installed files
- SPDX document namespace with a unique identifier per build

No additional SBOM tooling, scanning agent, or post-processing step is required.

### 3. Supply Chain Transparency for CVE Management

The SPDX document provides the complete package inventory needed to:
1. Query the NIST NVD (National Vulnerability Database) for CVEs affecting any installed component
2. Generate a VEX (Vulnerability Exploitability eXchange) supplement documenting which CVEs are not exploitable in the MedTech device context
3. Support the hospital IT team's vulnerability management process (most hospital security tools can ingest SPDX)

Without an SBOM, a newly disclosed CVE in a transitive dependency (e.g., `openssl` in a Yocto `busybox` dependency) would be invisible until a security researcher or regulatory auditor flagged it.

### 4. License Compliance Documentation

The MedTech device OS includes open-source components under GPL-2.0, LGPL-2.1, MIT, Apache-2.0, and BSD licenses. SPDX captures the license identifier for every package, enabling:
- Automated license compliance review (no GPL-3.0 components in read-only rootfs without copyleft review)
- A record of license obligations
- Customer-facing open-source disclosure (required by GPL-2.0 for distributed devices)

### 5. ISO/IEC Standard Status

SPDX is published as **ISO/IEC 5962:2021** (specification version 2.2.1), so the format is stable and publicly documented. CycloneDX is a de facto standard but does not yet hold ISO ratification at the time of this decision.

---

## SBOM Coverage Specification

The SPDX 2.2 SBOM generated for each MedTech device OS release MUST include:

| Coverage Area | SPDX Field | Requirement |
|---|---|---|
| Package name | `PackageName` | Every installed recipe |
| Package version | `PackageVersion` | Every installed recipe |
| License | `PackageLicenseConcluded` | Every installed recipe (NOASSERTION not acceptable) |
| Source URL | `PackageDownloadLocation` | Every installed recipe |
| File checksums | `FileChecksum` | SHA-256 for all installed binaries |
| Supplier | `PackageSupplier` | Where available |
| Document namespace | `DocumentNamespace` | Unique URI per build |
| SPDX version | `SPDXVersion` | SPDX-2.2 |

---

## Consequences

### Positive

- SBOM generated automatically by the Yocto build system at zero additional tooling cost
- Every GitHub Release has a machine-readable, complete package inventory attached
- CVE monitoring can be automated by querying NIST NVD against SPDX package list
- Package licenses are recorded with every release
- The format is an international standard (ISO/IEC 5962:2021)

### Negative

- SPDX 2.2 does not natively include VEX (Vulnerability Exploitability eXchange) documents — a VEX supplement must be generated separately if needed
- SPDX JSON schema is verbose; large images produce large SBOM files (mitigated by storing as compressed release artifact)
- `create-spdx` Yocto class requires `meta-spdxscanner` layer and adds approximately 5–10 minutes to release build time

### Neutral

- CycloneDX VEX support is noted as a future option; a CycloneDX conversion from SPDX output is feasible if hospital security teams require CycloneDX format specifically

---

## Alternatives Considered

| Alternative | Reason Rejected |
|---|---|
| CycloneDX | Excellent tooling but not natively supported by Yocto `create-spdx`; would require a secondary scanning pass; VEX support is the only significant advantage over SPDX 2.2 for this use case |
| Manual SBOM spreadsheet | Error-prone; not machine-readable; not scalable across Yocto image builds with hundreds of packages |
| No SBOM | Vulnerable components in the image would go unnoticed, and the project would not exercise the SBOM practice |
| SWID Tags (ISO/IEC 19770-2) | Designed for software inventory management, not supply chain transparency; not referenced in FDA guidance; no Yocto native support |

---

## Standards References

These standards and guidance documents are learning references. The concepts are described in our own words. The project is not a medical device, makes no regulatory submission and claims no conformity.

| Standard | Relationship to This Decision |
|---|---|
| **FDA Cybersecurity Premarket Guidance (2023 edition, since revised)** | Source of the SBOM practice. No submission is planned. |
| **ISO/IEC 5962:2021 (SPDX 2.2.1)** | International standard for the SBOM format family used here. |
| **NTIA Minimum Elements for a Software Bill of Materials (Jul 2021)** | SPDX 2.2 covers all seven NTIA minimum elements: supplier, component name, version, unique identifier, dependency relationships, author, and timestamp. |
| **IEC 62304:2015 §8** | Informs the practice of listing software items and versions per release. |
| **ISO 14971:2019 §7** | SBOM enables the identification of vulnerable third-party components as a hazard. Automated CVE scanning against the SPDX package list is a risk monitoring activity under §7. |
| **EU Cyber Resilience Act (CRA)** | Background on why SBOMs matter for connected products. Not assessed for this project. |

---

## Review Date

This decision should be revisited if:
- SPDX 3.0 becomes the Yocto default — upgrade path is straightforward (Yocto `create-spdx` class will be updated)
- A VEX automation requirement emerges — consider adding CycloneDX VEX generation as a supplementary artifact alongside SPDX 2.2
- The EU Cyber Resilience Act is finalized and specifies a format requirement that differs from SPDX 2.2

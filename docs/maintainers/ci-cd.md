# CI/CD pipeline

How device-os is built, verified and released on GitHub-hosted runners. All jobs run on free public runners (`ubuntu-24.04`), and the sstate cache lives in the free Actions cache (10 GB per repository).

## Workflows

| Workflow | Trigger | Purpose |
|---|---|---|
| `ci.yml` | pull requests, pushes to `main` | Feedback on every change. Required check: **CI Status** |
| `build-image.yml` | `workflow_call` only | The image gates, shared by CI, nightly and release |
| `build-raspberrypi.yml` | called by the workflows below, manual | Raspberry Pi 4 SD card image |
| `build-all-targets.yml` | pull requests with the `build-all-targets` label | Adds the Raspberry Pi 4 image to a PR |
| `nightly.yml` | every 3 days, the 1st of the month (cold), manual | Keeps the cache warm and proves `main` still builds and boots from source |
| `cve-scan.yml` | every night, manual | Checks the newest `main` images for known vulnerabilities, without building |
| `update-versions.yml` | weekdays (services), monthly (layers), manual | Opens version update PRs. See [Service versions](#service-versions) and [Yocto layers](#yocto-layers) |
| `release.yml` | manual (Actions → Release) | One-click release train. See [RELEASING.md](../../RELEASING.md) |

```
PR / push main ──► ci.yml ─┬─► Static checks
                           └─► Detect changes ──► Image build ──► build-image.yml
                                                                    ├─ Image build (bitbake, SBOM, bundle)
                                                                    ├─ QEMU smoke  (boot + E2E + evidence)
                                                                    ├─ Fault scenarios (second boot, on a copy)
                                                                    ├─ Device to cloud (against a cloud release)
                                                                    └─ Validation evidence (both results in one table)
nightly.yml ───────────────────────────────────────► build-image.yml (save cache; monthly: cold, no cache)
release.yml ─► Plan ─► build-image.yml (read-only cache) ─► Publish (environment approval)
```

## ci.yml jobs

| Job | Runs when | What it proves |
|---|---|---|
| Detect changes | always | Picks the tier from the changed paths (`scripts/ci-yocto-targets.sh`) |
| Static checks | always | actionlint, reusable-workflow permission ceilings, GitHub Actions pinned to commits, `layers.lock` format, `bash -n` on `scripts/`, service units stay sandboxed (`scripts/check-unit-security.sh`: `systemd-analyze security` exposure at most 2.0), E2E harness compiles, no dev/SDK/Vulkan/Wayland/X11 packages in image recipes |
| Image build | any non-Markdown change under `yocto/` (recipes, `SRCREV`/`PV` and contract pins, files a recipe installs, conf, classes), the E2E harness, or the image build definition (`build-image.yml`, `yocto-*` and `package-verify-bundle` actions), on PRs and on `main` | Everything in `build-image.yml`, including the QEMU smoke. PRs restore the sstate cache read-only, so a recipe-only change rebuilds little. Runs at the same time as the static checks |
| CI Status | always | Fails if any job above failed or was cancelled. This is the one required check |

Superseded PR runs are cancelled. Builds on `main` always finish so the cache is saved.

## build-image.yml gates

1. **Setup.** Install host tools, check out the layers pinned in `yocto/layers.lock`, and restore the sstate cache (unless the build is cold). Preinstalled tools are deleted from the runner only for a cold build or when less than 60 GB is free, because deleting takes minutes.
2. **Preflight.** `bitbake -c fetch` for the MedTech recipes: fails in minutes on broken metadata, a bad `SRCREV` or an unreachable source.
3. **Build.** `bitbake -k core-image-medtech` with SPDX always on, so task hashes match the cache. On failure, `.github/actions/yocto-failure-forensics` prints the failed task logs and uploads them.
4. **Image policy.** The image exists, the manifest contains no `-dbg`/`-dev`/`-staticdev` or debug tools, and the Python runtime passes its sanity check.
5. **SBOM.** The SPDX archive is collected. An image without one fails.
6. **Bundle.** `package-verify-bundle` produces the bundle, manifest and `SHA256SUMS`, uploaded as the `qemu-image-medtech` artifact.
6a. **Dev image (optional).** With `dev_image`, `core-image-medtech-dev` is built after the release image in the same tree (about 2 minutes). `ci.yml` sets it only when image recipes, `medtech-image.bbclass`, `openssh` or `firstboot-ssh-setup` change; `nightly.yml` always sets it and uploads `qemu-image-medtech-dev` for 7 days; `release.yml` never does. It is never packaged and has no SBOM. See [Dev and release image](../guides/dev-vs-release-image.md).
7. **QEMU smoke.** `scripts/e2e-qemu.sh` boots the uploaded artifact and checks that:
   - the services start;
   - the broker is device-only;
   - the UI backend is Connected with fresh data;
   - the dashboard renders in Chromium.

   It uploads `qemu-e2e-evidence-<sha>` for 30 days.
8. **Fault scenarios.** In its own job, `scripts/e2e-qemu.sh --scenarios` boots the image again and runs `tests/e2e/device_scenarios.py` on the device: late broker, two patients, bad messages, a stopped heart, a silent feed, an edge crash, and the shipped publisher switched to its `critical` scenario until the screen shows HIGH risk. The test files go into a copy of the rootfs, never into the artifact. It uploads its logs as `fault-scenarios-<sha>` for 30 days.
9. **Device to cloud.** `scripts/e2e-qemu.sh --cloud` connects the image to a medtech-telemetry-cloud release on the same machine. The release is pinned in `tests/e2e/cloud/docker-compose.yml`; see [Cloud version](#cloud-version). It uploads the logs and results as `device-to-cloud-<sha>` for 30 days.
10. **Validation evidence.** Combines the results of 7 and 9 into one `evidence.md`, `.html` and `.png`, uploaded as `validation-evidence-<sha>`. The release notes use it, and a release does not publish unless every check in it passed.

## Service versions

`update-versions.yml` compares the service recipes with the image tags in `docker-compose.yml` on `medtech-platform` `main`. When the platform is ahead, it opens one `chore(deps)` pull request that:

- sets `PV` and `SRCREV` of each service that is behind;
- moves the telemetry contract in `medtech-system.bb` if a service pins a newer one.

Following the platform, not the latest releases, means that the image only gets versions that passed the system tests together. The pull request runs the full image build and device tests.

- **Timing:** weekdays at 10:00 UTC. To check at once after a platform bump merges, use **Actions → Update versions → Run workflow**.
- **Needs a person:** a new dependency, setting, file or MQTT topic. Push that recipe or access list change to the same branch.
- **One at a time:** while any open pull request changes these recipes, no new one is opened. Close a pull request without merging and the next run opens it again.
- **Token:** the `CD_PAT` secret, with write access to contents and pull requests, starts CI by itself. Without it, allow GitHub Actions to create pull requests in the repository settings, and click **Approve workflows to run** on each pull request.

## Yocto layers

On the 2nd of each month `update-versions.yml` opens one `build(deps)` pull request for the pins in `yocto/layers.lock` and `yocto/layers-raspberrypi.lock`:

- `poky` moves to the newest point release of its series, such as `yocto-5.0.22`.
- The other layers have no releases, so they move to the newest commit of their `scarthgap` branch.

The pull request has the `build-all-targets` label, so the Raspberry Pi image is built too. Most packages rebuild, which takes hours. To update at once, run the workflow with the target `layers`. Moving to another Yocto series is a manual change.

## Cloud version

Dependabot checks the cloud's published images every weekday and opens a `chore(deps)` pull request when a newer release exists. That pull request runs the full image build, including **Device to cloud** against the new release, so review it like any other change. To check at once, use **Insights → Dependency graph → Dependabot → Check for updates**.

## Raspberry Pi 4 image

`build-raspberrypi.yml` builds, packages and checks an SD card image. Which targets are built when:

| Trigger | QEMU | Raspberry Pi 4 |
|---|---|---|
| Pull request | yes, when its files affect the image | no |
| Pull request with the `build-all-targets` label | yes | yes, on every push while the label is on |
| Push to `main` | yes, when its files affect the image | no |
| Nightly (every 3 days) | yes | yes |
| Monthly cold build | yes | no |
| Release | yes | yes; the release does not publish if it fails |
| Actions → Raspberry Pi image → Run workflow | no | yes |

- **Reuses QEMU packages.** `yocto/meta-medtech/conf/machine/medtech-raspberrypi4-64.conf` uses the `qemuarm64` CPU tune (Cortex-A57, same Armv8-A instruction set as the Pi's Cortex-A72), so package hashes match the QEMU cache. Keep the two tunes the same.
- **Layer and settings:** `yocto/layers-raspberrypi.lock`, `yocto/conf/raspberrypi4.conf` and `yocto/meta-medtech/dynamic-layers/raspberrypi/`. QEMU builds do not use these files, so a PR that changes only them builds nothing unless it has the label.
- **Checks:** no debug packages, one SBOM, and `scripts/verify-raspberrypi-image.sh` opens the finished image and checks the boot files, serial console, version, model path, root lock and licence texts.
- **Not checked:** that it boots. There is no Pi in CI, so release notes mark the image as not tested on a board.
- **Output:** the `raspberrypi4-image-medtech` artifact, kept 7 days: `.wic.gz`, `.wic.bmap`, package list, SPDX SBOM and `SHA256SUMS`.
- **Label failures:** `build-all-targets.yml` is not a required check, so look at it before merging a labelled PR.

### Known gaps

| Gap | Why it matters | Next step |
|---|---|---|
| Not started on a real board | A good build does not prove that it boots | Test on a Pi 4 and record the result in [board options](../reference/board-options.md) |
| No hardware clock | Time is wrong after power-up until the network provides it, so vitals get wrong timestamps and TLS can fail | Add a clock module, or hold the services until time is synced |
| CVE scan reports only | Nobody is alerted to a new serious CVE, and known false alarms stay in the list | Review the first reports, record what does not apply with `CVE_STATUS`, then fail the scan on new critical ones |
| Source code of the GPL packages is not attached to releases, on either image | Sharing GPL binaries requires offering their source | Add Yocto's `archiver` output to releases |
| The SBOM leaves out the closed Broadcom boot firmware | It is not an installed package, so `create-spdx` does not see it | Record its version by hand; the pin is in `meta-raspberrypi` |

## CVE scan

`cve-scan.yml` runs every night, also when `main` has not changed, because new CVEs are published every day. It builds nothing. For each image it:

1. finds the newest image artifact built on `main`;
2. runs [sbom-cve-check](https://sbom-cve-check.readthedocs.io/) on its SBOM, with the CVE lists of NVD and cve.org;
3. leaves out what Yocto already patched, using `vex.json` from the same build;
4. writes a summary to the run page and uploads the full list as `cve-report-<image>` for 30 days.

- **Red means the scan could not run**, not that it found a CVE. Read the summary for findings.
- **Matches go by version number.** Check whether a CVE applies to this device before acting. Record one that does not apply with `CVE_STATUS` in the recipe.
- **Kernel CVEs are only counted.** The SBOM does not say which drivers are built.
- **Tool versions** are pinned with hashes in `scripts/cve-scan-requirements.txt`.

## Job summary

A QEMU run has one summary section with nothing collapsed. GitHub shows a section per job, so the jobs upload their parts and only the `Summary` job at the end writes to the run page:

1. **Jobs:** result, duration and a link to the log of each job.
2. **Image:** built or not, build time, share of tasks reused from the cache, and size with the change from the last `main` build.
3. **Failures** (recipe, task and the last 20 log lines, or the parse errors) and **warnings,** each once with a count.
4. **Packages** added, removed or changed since the last `main` build.
5. **Build details:** layer commits, the 25 slowest tasks, tasks run and restored.
6. **Runner footprint:** time and disk per phase, build tree sizes, cache use.
7. **Tests:** fault scenarios and validation evidence.

The Raspberry Pi image is a single job and writes parts 2 to 6 itself.

The last `main` build is a package list and an image size in a small cache (`image-baseline-<machine>-*`), written only by `main` builds. When it is missing, the summary says so.

## Cache rules

- **Writers:** only pushes to `main` (`ci.yml`) and the warm nightly. Pull requests and releases restore read-only, so untrusted content never seeds objects a release reuses.
- **Key:** `yocto-sstate-<scope>-<layers.lock hash>-<run>`, falling back to the newest entry of the scope. `yocto-sstate-save` drops superseded objects and does not save above a budget below the 10 GB limit.
- **Retention:** after a successful save on `main`, the `cache-gc` job in `build-image.yml` deletes every older `yocto-sstate-*` entry and keeps only the newest, so steady state is one entry (about 1.3 GB) instead of one per `main` build.
- **Raspberry Pi:** a second, small cache (`raspberrypi-sstate-v1-*`) holds only what the QEMU cache does not, mainly the kernel. Builds read it as an sstate mirror. Only `main` writes it, and only when something new was built.
- **Cold build:** the monthly nightly restores nothing and saves nothing. It is the reproducibility and cache-poisoning check.

## Failure handling

| Symptom | Where to look |
|---|---|
| Static checks red | The failing step's log. actionlint output names file and line |
| Image build red | **Failures** in the job summary, then the `yocto-debug-<target>` artifact (task logs, run scripts, `bitbake -e`) |
| Fault scenarios red | The `fault-scenarios-<sha>` artifact: `scenarios.txt`, `console.log` |
| QEMU smoke red | The `qemu-e2e-evidence-<sha>` artifact: `evidence.png`, `console.log`, `report.json`, `ui-report.json` |
| Slow job, disk or cache pressure | **Runner footprint** in the job summary (`scripts/ci-runner-telemetry.sh`): time per phase, disk per phase, build tree sizes, repo cache usage and free-tier flags |
| Nightly skipped | Expected when `main` has not changed since a green build less than 5 days old |

## Files

| File | Purpose |
|---|---|
| `.github/workflows/ci.yml`, `build-image.yml`, `nightly.yml`, `release.yml` | The pipeline |
| `.github/workflows/build-raspberrypi.yml`, `build-all-targets.yml`, `scripts/verify-raspberrypi-image.sh` | Raspberry Pi 4 image build and content checks |
| `.github/actions/yocto-setup` | Runner prep, pinned layers, build dir, cache restore |
| `.github/actions/yocto-sstate-save` | Cache prune and save |
| `.github/actions/yocto-failure-forensics` | Failed-task diagnostics |
| `.github/actions/yocto-build-summary`, `scripts/ci-build-summary.py` | Job summary, tested by `tests/test_ci_build_summary.py` |
| `.github/actions/package-verify-bundle` | Bundle, manifest, checksums |
| `scripts/e2e-qemu.sh`, `tests/e2e/` | QEMU boot and E2E checks, evidence report |
| `tests/e2e/cloud/docker-compose.yml`, `.github/dependabot.yml` | Cloud release under test, and the updates for it and the actions |
| `.github/workflows/update-versions.yml`, `scripts/update-services.py`, `scripts/update-layers.py` | Service, contract and layer updates, tested by `tests/test_update_*.py` |
| `yocto/layers.lock` | Layer pins used by CI and `scripts/quick-setup.sh` |

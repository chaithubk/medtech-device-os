# ADR-007 — LiteRT as the device inference runtime

| Field | Value |
|---|---|
| **ADR ID** | ADR-007 |
| **Title** | Replace the TensorFlow Lite 2.14 recipe with LiteRT 2.5.0 built from source |
| **Status** | Accepted |
| **Date** | 2026-12-20 |
| **Deciders** | Platform architecture (Kris) |
| **Affected Repos** | `medtech-device-os` (primary), `medtech-edge-analytics` (runtime import) |
| **Supersedes** | The `tensorflow-lite_2.14.0.bb` recipe (no prior ADR) |

---

## Context

`medtech-edge-analytics` scores sepsis risk with a `.tflite` model. Until this change the
device image built the interpreter from `tensorflow/tensorflow` v2.14
(`recipes-support/tensorflow-lite/tensorflow-lite_2.14.0.bb`) and shipped it as the
`tflite_runtime` Python module.

- **TensorFlow Lite is in maintenance.** Google moved the TFLite runtime to a separate
  project, LiteRT (`google-ai-edge/LiteRT`), and deprecated `tf.lite.Interpreter`
  (scheduled for deletion in TF 2.20). New fixes land in LiteRT; v2.14 (2023) gets none.
  For a SOUP item under IEC 62304 that means no supported path for anomaly or CVE fixes.
- **Hosts already moved.** edge-analytics loads models through `ai_edge_litert` first
  (edge #61) and exports them through LiteRT (edge #63). The device was the last place
  where the interpreter came from the TensorFlow repository, so CI and the device ran
  different runtimes.
- **No i.MX8MP hardware yet.** QEMU arm64 (ADR-004) is the only target. NPU delegates
  are a Stage 2 hardware question and do not need to be settled now.

## Decision

Build LiteRT v2.5.0 from source in `recipes-support/litert/litert_2.5.0.bb` and ship it as
`python3-ai-edge-litert`, exposing `ai_edge_litert.interpreter`, the same import path as
the PyPI wheel. Delete the TensorFlow 2.14 recipe in the same change.

- Source: the `tflite/` CMake tree of `google-ai-edge/LiteRT` at tag v2.5.0
  (`e12b78b3`), with the same `FETCHCONTENT_SOURCE_DIR_*` approach as device-os #72:
  every third-party source is in `SRC_URI`, pinned to the revision LiteRT's
  `tflite/tools/cmake/modules/*.cmake` uses, and `do_configure` runs offline.
- Build: ruy on; XNNPACK, GPU, NNAPI and external delegates off (unchanged from 2.14,
  except NNAPI/GPU now explicitly off). The image keeps no TensorFlow package.
- Python packaging: two patches.
  `0001-python-package-the-interpreter-as-ai_edge_litert.patch` rewrites the
  `tflite_runtime` imports in `interpreter.py` and `metrics_portable.py` to
  `ai_edge_litert`; the patched files are byte-identical to the ones in the
  `ai_edge_litert` 2.5.0 wheel on PyPI.
  `0002-python-build-the-interpreter-wrapper-without-xnnpack.patch` guards the
  wrapper's opt-in XNNPACK code with `TFLITE_KERNEL_USE_XNNPACK`; without it the
  wrapper fails at import with an undefined `TfLiteXNNPackDelegateOptionsDefault`
  when XNNPACK is off. The wrapper also needs
  `tensorflow/python/lib/core/pybind11_lib.h`, fetched like the other TF headers.
  The upstream CMake pip flow at v2.5.0 misses both, and installs the module
  under the wrong file name; the recipe installs it as
  `_pywrap_litert_interpreter_wrapper.so`, the name the pybind11 module declares.
- Fetch hygiene: every source is a git checkout at a pinned `SRCREV` or a file with a
  sha256; no GitHub archive tarballs (OouraFFT is fetched by git at its `v1.0` tag,
  whose tree is identical to the archive `fft2d.cmake` pins). The bundled sources sit
  outside `${S}`/`${B}`, so the recipe extends `DEBUG_PREFIX_MAP` to keep build paths
  out of the binaries. `do_recipe_qa` and `do_package_qa` report nothing for `litert`.
- Both patches are permanent for this configuration: 0001 for as long as the device
  builds with CMake (upstream applies the same rewrite only in its Bazel wheel build),
  0002 for as long as XNNPACK stays off. Re-check both on each LiteRT bump.
- Guard: `scripts/verify-release-package.sh` fails a release bundle that lacks
  `python3-ai-edge-litert` or contains any TensorFlow package.

## Options considered

| | A. LiteRT from source (chosen) | B. Prebuilt PyPI wheel | C. Keep TFLite 2.14 |
|---|---|---|---|
| Upstream support | Supported | Supported | None |
| Provenance | Every source through `do_fetch`, in SPDX | One opaque binary with bundled libraries | As today |
| Extra runtime deps | None (numpy only) | protobuf, tqdm, ml_dtypes, flatbuffers, backports.strenum recipes | None |
| Rebuild what we ship | Yes | No | Yes |
| Effort | Re-pin deps, one patch | Low | None |

**B rejected:** a binary wheel is SOUP we cannot rebuild or patch, its bundled shared
libraries hide from the SBOM, and it drags in five Python packages the device does
not need. **C rejected:** an unsupported SOUP item with a known end of support.

## SOUP and SBOM impact (IEC 62304, ADR-005)

| Field | Before | After |
|---|---|---|
| SOUP item | TensorFlow Lite runtime | LiteRT runtime (TFLite interpreter) |
| Supplier / source | Google, `github.com/tensorflow/tensorflow` | Google, `github.com/google-ai-edge/LiteRT` |
| Version | 2.14.0 | 2.5.0 (`e12b78b3`) |
| Licence | Apache-2.0 | Apache-2.0 |
| Packages in image | `tensorflow-lite`, `python3-tensorflow-lite` | `litert`, `python3-ai-edge-litert` |
| Bundled sources | abseil, eigen, farmhash, fft2d, flatbuffers 23.5.26, gemmlowp, cpuinfo, ml_dtypes, ruy, pthreadpool, FXdiv, neon2sse | abseil 20260526.0, eigen, farmhash, fft2d, flatbuffers 25.9.23, gemmlowp, cpuinfo, ml_dtypes, ruy; 12 header-only TensorFlow/XLA files at tag v2.21.0 |
| Local patches | none | 2 (Python packaging, XNNPACK guard) |
| Intended use | Run the sepsis `.tflite` model on CPU | Unchanged |

The SPDX document produced with `MEDTECH_ENABLE_SPDX` lists the new recipe and each
`SRC_URI` entry with its checksum. Known-anomaly review for the SOUP record: the LiteRT
GitHub issues and the CVE feeds for `litert` and `tensorflow-lite` at each version bump.

## Verification

- The `image` CI tier (`scripts/ci-yocto-targets.sh`, any `yocto/` change) builds the
  image and boots it in QEMU. `tests/e2e/qemu_smoke.py` requires a fresh sepsis
  prediction on `/api/state` and `medtech/predictions/status` = `ok`, so the interpreter
  must load and score on the device.
- Host build of the same configuration (2026-12-20): the recipe's CMake flags,
  pinned sources and both patches, built natively with CMake 3.28 and GCC 13 (the
  scarthgap versions). The resulting `ai_edge_litert` module scored 2,000 seeded
  random inputs on each committed model (`sepsis_model_qemu.tflite`,
  `sepsis_model.tflite`, `imx8-compatible-sepsis.tflite`) **bit-identically** to the
  PyPI `ai_edge_litert` 2.5.0 wheel run with
  `OpResolverType.BUILTIN_WITHOUT_DEFAULT_DELEGATES`.
- Hosts versus device: the PyPI wheel applies XNNPACK by default; the device build
  does not (XNNPACK was off in the 2.14 recipe too). On the same 2,000 random inputs
  the wheel's default path differed from its builtin kernels on 38 outputs, by up to
  14 int8 steps. The device keeps the builtin kernels: XNNPACK would add four more
  SOUP sources (XNNPACK, pthreadpool, FP16, FXdiv) and change device numerics. Host
  parity tests in edge-analytics must therefore use
  `OpResolverType.BUILTIN_WITHOUT_DEFAULT_DELEGATES` to score the way the device does.
- `scripts/verify-release-package.sh` enforces the package set on every release bundle.

## Consequences

- The edge-analytics revision pinned in the image must import `ai_edge_litert`. Edge
  releases up to v2.6.1 import only `tflite_runtime`, so this change pins edge v2.7.0
  (edge #61 and #63) in the same PR.
- The device no longer provides `tflite_runtime`; that import path in edge-analytics
  is dead on the device and is removed there.
- The first build of the recipe is a cold compile (`do_compile` 10m30s on the CI
  runner, PR #95); `main` warms the sstate cache afterwards (ADR-006).
- LiteRT 2.x drops the legacy hardware delegates, including NXP's VX delegate. The
  i.MX8MP NPU path (NXP eIQ TFLite + VX delegate, or a LiteRT NPU accelerator if NXP
  ships one) is decided with the hardware and recorded as a separate SOUP decision.
  CPU inference with LiteRT stays the reference path either way.

## References

- LiteRT repository: <https://github.com/google-ai-edge/LiteRT>
- LiteRT CMake builds: <https://developers.google.com/edge/litert/build/cmake_litert>,
  <https://developers.google.com/edge/litert/build/cmake_pip>
- `ai-edge-litert` on PyPI: <https://pypi.org/project/ai-edge-litert/>
- ADR-004 (QEMU arm64 validation), ADR-005 (SPDX SBOM), ADR-006 (CI/CD pipeline)

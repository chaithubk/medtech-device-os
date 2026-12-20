SUMMARY = "LiteRT runtime (TFLite interpreter) with the ai_edge_litert Python module"
DESCRIPTION = "LiteRT, the successor to TensorFlow Lite, built from the tflite/ \
CMake tree of google-ai-edge/LiteRT. Ships the C++ runtime (libtensorflow-lite.so) \
and the ai_edge_litert.interpreter Python module that medtech-edge-analytics \
loads. Decision record: docs/adr/ADR-007-litert-device-runtime.md."
HOMEPAGE = "https://github.com/google-ai-edge/LiteRT"
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://LICENSE;md5=86d3f3a95c324c9479bd8986968f4327"

# LiteRT 2.x keeps the TFLite 2.x ABI and library name: libtensorflow-lite.so.2.
LITERT_MAJOR = "2"

# The tflite/ CMake build pulls its third-party sources with FetchContent at
# configure time. Fetch them here instead, at the revisions LiteRT v2.5.0 pins
# in tflite/tools/cmake/modules/*.cmake, so every source goes through do_fetch
# (checksummed, mirrorable, in the SPDX output) and do_configure needs no
# network. XNNPACK, GPU and NNAPI are off, so pthreadpool, FP16, XNNPACK and
# the GPU headers are not built; NEON_2_SSE is only used on x86.
#
# tflite/tools/cmake/modules/Findtensorflow_headers.cmake downloads a fixed set
# of header-only TensorFlow/XLA sources at configure time. They are fetched here
# with the same tag and sha256 values as that file and laid out in
# do_configure; no TensorFlow package is built or installed. The Python
# wrapper also includes tensorflow/python/lib/core/pybind11_lib.h, which that
# file does not list (the upstream CMake pip build misses it), so it is
# fetched the same way.
TF_HEADERS_TAG = "v2.21.0"
TF_HEADERS_URL = "https://raw.githubusercontent.com/tensorflow/tensorflow/${TF_HEADERS_TAG}"

SRC_URI = " \
    git://github.com/google-ai-edge/LiteRT.git;protocol=https;nobranch=1;name=litert \
    git://github.com/abseil/abseil-cpp.git;protocol=https;nobranch=1;name=abseil;destsuffix=litert-deps/abseil-cpp \
    git://gitlab.com/libeigen/eigen.git;protocol=https;nobranch=1;name=eigen;destsuffix=litert-deps/eigen \
    git://github.com/google/farmhash.git;protocol=https;nobranch=1;name=farmhash;destsuffix=litert-deps/farmhash \
    git://github.com/google/flatbuffers.git;protocol=https;nobranch=1;name=flatbuffers;destsuffix=litert-deps/flatbuffers \
    git://github.com/google/gemmlowp.git;protocol=https;nobranch=1;name=gemmlowp;destsuffix=litert-deps/gemmlowp \
    git://github.com/pytorch/cpuinfo.git;protocol=https;nobranch=1;name=cpuinfo;destsuffix=litert-deps/cpuinfo \
    git://github.com/jax-ml/ml_dtypes.git;protocol=https;nobranch=1;name=mldtypes;destsuffix=litert-deps/ml_dtypes \
    git://github.com/google/ruy.git;protocol=https;nobranch=1;name=ruy;destsuffix=litert-deps/ruy \
    git://github.com/petewarden/OouraFFT.git;protocol=https;nobranch=1;name=fft2d;destsuffix=litert-deps/OouraFFT \
    ${TF_HEADERS_URL}/third_party/fft2d/fft.h;name=tfh-fft;downloadfilename=tensorflow-${TF_HEADERS_TAG}-fft-fft.h;subdir=tf-headers-dl \
    ${TF_HEADERS_URL}/third_party/fft2d/fft2d.h;name=tfh-fft2d;downloadfilename=tensorflow-${TF_HEADERS_TAG}-fft2d-fft2d.h;subdir=tf-headers-dl \
    ${TF_HEADERS_URL}/third_party/xla/xla/tsl/framework/convolution/eigen_convolution_helpers.h;name=tfh-convhelpers;downloadfilename=tensorflow-${TF_HEADERS_TAG}-convhelpers-eigen_convolution_helpers.h;subdir=tf-headers-dl \
    ${TF_HEADERS_URL}/third_party/xla/xla/tsl/framework/convolution/eigen_spatial_convolutions-inl.h;name=tfh-spatialconv;downloadfilename=tensorflow-${TF_HEADERS_TAG}-spatialconv-eigen_spatial_convolutions-inl.h;subdir=tf-headers-dl \
    ${TF_HEADERS_URL}/third_party/xla/xla/tsl/lib/random/philox_random.h;name=tfh-philox;downloadfilename=tensorflow-${TF_HEADERS_TAG}-philox-philox_random.h;subdir=tf-headers-dl \
    ${TF_HEADERS_URL}/third_party/xla/xla/tsl/lib/random/random_distributions_utils.h;name=tfh-randdist;downloadfilename=tensorflow-${TF_HEADERS_TAG}-randdist-random_distributions_utils.h;subdir=tf-headers-dl \
    ${TF_HEADERS_URL}/tensorflow/core/util/stat_summarizer_options.h;name=tfh-tfstatopts;downloadfilename=tensorflow-${TF_HEADERS_TAG}-tfstatopts-stat_summarizer_options.h;subdir=tf-headers-dl \
    ${TF_HEADERS_URL}/tensorflow/core/util/stats_calculator.h;name=tfh-tfstatscalc;downloadfilename=tensorflow-${TF_HEADERS_TAG}-tfstatscalc-stats_calculator.h;subdir=tf-headers-dl \
    ${TF_HEADERS_URL}/third_party/xla/xla/tsl/util/stat_summarizer_options.h;name=tfh-tslstatopts;downloadfilename=tensorflow-${TF_HEADERS_TAG}-tslstatopts-stat_summarizer_options.h;subdir=tf-headers-dl \
    ${TF_HEADERS_URL}/third_party/xla/xla/tsl/util/stats_calculator.cc;name=tfh-tslstatscalccc;downloadfilename=tensorflow-${TF_HEADERS_TAG}-tslstatscalccc-stats_calculator.cc;subdir=tf-headers-dl \
    ${TF_HEADERS_URL}/third_party/xla/xla/tsl/util/stats_calculator.h;name=tfh-tslstatscalc;downloadfilename=tensorflow-${TF_HEADERS_TAG}-tslstatscalc-stats_calculator.h;subdir=tf-headers-dl \
    ${TF_HEADERS_URL}/tensorflow/python/lib/core/pybind11_lib.h;name=tfh-pybind11lib;downloadfilename=tensorflow-${TF_HEADERS_TAG}-pybind11lib-pybind11_lib.h;subdir=tf-headers-dl \
    file://0001-python-package-the-interpreter-as-ai_edge_litert.patch \
    file://0002-python-build-the-interpreter-wrapper-without-xnnpack.patch \
"

SRCREV_FORMAT = "litert"
# Tag v2.5.0 (lightweight)
SRCREV_litert = "e12b78b3e474e4e6f35cb9d15258d3f4b6d9c765"
# abseil-cpp.cmake pins tag 20260526.0; this is the commit it points to.
SRCREV_abseil = "5650e9cf76d3be4318d5fa3af38ee483ddfd5e4a"
SRCREV_eigen = "48f0b66cb2c41a392f88be7485205f71b97b1a16"
SRCREV_farmhash = "0d859a811870d10f53a594927d0d0b97573ad06d"
# flatbuffers.cmake pins tag v25.9.23; this is the commit it points to.
SRCREV_flatbuffers = "187240970746d00bbd26b0f5873ed54d2477f9f3"
SRCREV_gemmlowp = "16e8662c34917be0065110bfcd9cc27d30f52fdf"
SRCREV_cpuinfo = "783a616b2197d7e48d6507210d1d0009fbf1f590"
SRCREV_mldtypes = "00d98cd92ade342fef589c0470379abb27baebe9"
SRCREV_ruy = "2af88863614a8298689cc52b1a47b3fcad7be835"
# fft2d.cmake pins the v1.0 archive of petewarden/OouraFFT (sha256 5f4dabc2...).
# Fetched by git at the commit tag v1.0 points to: the tree is identical to that
# archive, and GitHub archives are not byte-stable (insane.bbclass src-uri-bad).
SRCREV_fft2d = "c6fd2dd6d21397baa6653139d31d84540d5449a2"
SRC_URI[tfh-fft.sha256sum] = "2db045d17dfd4b4fa5201e86a1653f0c0b7741e14c927f0c426007127109e825"
SRC_URI[tfh-fft2d.sha256sum] = "b24c63e77d5daf3affd7386085c41c046f3ad0c8dcab56a621fd8e84a5af5c1a"
SRC_URI[tfh-convhelpers.sha256sum] = "3fd52ebb0f14b9c4f3b3e225d1e7b29c712c3046d34e07936bfec0e0c1f41152"
SRC_URI[tfh-spatialconv.sha256sum] = "c0bec189723d52b4495dec62e197e2a4ffe7725bc313676984384e8b8fbb7a13"
SRC_URI[tfh-philox.sha256sum] = "7a7659f95c59419373261af305736311bfd839b281259703b23f4df9b391a43e"
SRC_URI[tfh-randdist.sha256sum] = "1d65158a878510a1ec5835c5f26962b0ebe45bd56ecaec7e38314a8ac5e7a517"
SRC_URI[tfh-tfstatopts.sha256sum] = "e91f94b2fbb7e3a8d8b99664a1ff2443088ca1433b4372b1fcd2477b78492b3b"
SRC_URI[tfh-tfstatscalc.sha256sum] = "8d80ca00444162a55a288b3b7369f314e5cf65a3258387aef4af1df39db08e0a"
SRC_URI[tfh-tslstatopts.sha256sum] = "9f7d7cc5de38ae6e97a8982dc386a012ed70144c768ef2525fd25054de41c2b2"
SRC_URI[tfh-tslstatscalccc.sha256sum] = "704c6d22240a521a7cbee591cd932121f0f6dcbaf179037758a7f3bd4d851e82"
SRC_URI[tfh-tslstatscalc.sha256sum] = "f5628ba1fbf39e7c4d2b280ff78c8daba40d9d462a97f8aa2abc0c5371b9f241"
SRC_URI[tfh-pybind11lib.sha256sum] = "94762f9cbddd0ee5d2e4a985c0759d1d5db5cae5f03f054cf89fc3084022b433"

# <SRC_URI name without tfh->:<include path under TENSORFLOW_HEADERS_INCLUDE_DIR>
TF_HEADERS_LAYOUT = " \
    fft:third_party/fft2d/fft.h \
    fft2d:third_party/fft2d/fft2d.h \
    convhelpers:xla/tsl/framework/convolution/eigen_convolution_helpers.h \
    spatialconv:xla/tsl/framework/convolution/eigen_spatial_convolutions-inl.h \
    philox:xla/tsl/lib/random/philox_random.h \
    randdist:xla/tsl/lib/random/random_distributions_utils.h \
    tfstatopts:tensorflow/core/util/stat_summarizer_options.h \
    tfstatscalc:tensorflow/core/util/stats_calculator.h \
    tslstatopts:xla/tsl/util/stat_summarizer_options.h \
    tslstatscalccc:xla/tsl/util/stats_calculator.cc \
    tslstatscalc:xla/tsl/util/stats_calculator.h \
    pybind11lib:tensorflow/python/lib/core/pybind11_lib.h \
"

S = "${WORKDIR}/git"
LITERT_DEPS = "${WORKDIR}/litert-deps"
TF_HEADERS_DIR = "${WORKDIR}/tensorflow-headers"
OECMAKE_SOURCEPATH = "${S}/tflite"

# The bundled sources sit outside ${S} and ${B}, which the default
# DEBUG_PREFIX_MAP covers, so abseil's __FILE__ strings kept build paths
# (do_package_qa buildpaths). Map them to the debug source dir as well.
DEBUG_PREFIX_MAP:append = " \
    -fmacro-prefix-map=${LITERT_DEPS}=${TARGET_DBGSRC_DIR}/litert-deps \
    -fdebug-prefix-map=${LITERT_DEPS}=${TARGET_DBGSRC_DIR}/litert-deps \
    -fmacro-prefix-map=${TF_HEADERS_DIR}=${TARGET_DBGSRC_DIR}/tensorflow-headers \
    -fdebug-prefix-map=${TF_HEADERS_DIR}=${TARGET_DBGSRC_DIR}/tensorflow-headers \
"

inherit cmake python3native python3-dir

# No target abseil-cpp or flatbuffers: LiteRT builds its own pinned copies, and
# older headers from the sysroot must not shadow them. flatbuffers-native only
# satisfies the cross-compile check for a host flatc (TFLITE_HOST_TOOLS_DIR);
# flatc runs only for the XNNPACK and Metal delegates, both off.
DEPENDS = " \
    zlib \
    flatbuffers-native \
    python3 \
    python3-numpy \
    python3-pybind11 \
    python3-numpy-native \
    python3-pybind11-native \
    ninja-native \
"

OECMAKE_TARGET_COMPILE = "tensorflow-lite _pywrap_tensorflow_interpreter_wrapper"

EXTRA_OECMAKE = " \
    -DTFLITE_ENABLE_RUY=ON \
    -DTFLITE_ENABLE_XNNPACK=OFF \
    -DTFLITE_ENABLE_GPU=OFF \
    -DTFLITE_ENABLE_NNAPI=OFF \
    -DTFLITE_ENABLE_EXTERNAL_DELEGATE=OFF \
    -DBUILD_SHARED_LIBS=ON \
    -DCMAKE_BUILD_TYPE=Release \
    -DTFLITE_HOST_TOOLS_DIR=${STAGING_BINDIR_NATIVE} \
    -DFETCHCONTENT_FULLY_DISCONNECTED=ON \
    -DFETCHCONTENT_SOURCE_DIR_ABSEIL-CPP=${LITERT_DEPS}/abseil-cpp \
    -DFETCHCONTENT_SOURCE_DIR_EIGEN=${LITERT_DEPS}/eigen \
    -DFETCHCONTENT_SOURCE_DIR_FARMHASH=${LITERT_DEPS}/farmhash \
    -DFETCHCONTENT_SOURCE_DIR_FFT2D=${LITERT_DEPS}/OouraFFT \
    -DFETCHCONTENT_SOURCE_DIR_FLATBUFFERS=${LITERT_DEPS}/flatbuffers \
    -DFETCHCONTENT_SOURCE_DIR_GEMMLOWP=${LITERT_DEPS}/gemmlowp \
    -DFETCHCONTENT_SOURCE_DIR_CPUINFO=${LITERT_DEPS}/cpuinfo \
    -DFETCHCONTENT_SOURCE_DIR_ML_DTYPES=${LITERT_DEPS}/ml_dtypes \
    -DFETCHCONTENT_SOURCE_DIR_RUY=${LITERT_DEPS}/ruy \
    -DTENSORFLOW_HEADERS_INCLUDE_DIR=${TF_HEADERS_DIR} \
    -DPYTHON_TARGET_INCLUDE=${RECIPE_SYSROOT}${includedir}/${PYTHON_DIR} \
    -DNUMPY_TARGET_INCLUDE=${RECIPE_SYSROOT}${PYTHON_SITEPACKAGES_DIR}/numpy/core/include \
    -DPYBIND11_TARGET_INCLUDE=${RECIPE_SYSROOT}${PYTHON_SITEPACKAGES_DIR}/pybind11/include \
"

do_configure:prepend() {
    unset FC

    # The license check only guards FetchContent downloads. Every source here
    # comes through do_fetch and is recorded in the SPDX output instead.
    sed -i 's/^set(OVERRIDABLE_FETCH_CONTENT_LICENSE_CHECK ON)/set(OVERRIDABLE_FETCH_CONTENT_LICENSE_CHECK OFF)/' ${OECMAKE_SOURCEPATH}/CMakeLists.txt

    # The Python wrapper target gets no target Python, NumPy or pybind11
    # include paths when cross-compiling; add them after it is defined.
    # Guarded so a re-run of do_configure does not append twice.
    if ! grep -q 'PYBIND11_TARGET_INCLUDE' ${OECMAKE_SOURCEPATH}/CMakeLists.txt; then
        echo 'if(TARGET _pywrap_tensorflow_interpreter_wrapper)' >> ${OECMAKE_SOURCEPATH}/CMakeLists.txt
        echo '  target_include_directories(_pywrap_tensorflow_interpreter_wrapper PUBLIC ${PYTHON_TARGET_INCLUDE} ${NUMPY_TARGET_INCLUDE} ${PYBIND11_TARGET_INCLUDE})' >> ${OECMAKE_SOURCEPATH}/CMakeLists.txt
        echo 'endif()' >> ${OECMAKE_SOURCEPATH}/CMakeLists.txt
    fi

    # Lay out the header-only TensorFlow sources as Findtensorflow_headers.cmake would.
    rm -rf ${TF_HEADERS_DIR}
    for entry in ${TF_HEADERS_LAYOUT}; do
        key="${entry%%:*}"
        dst="${entry#*:}"
        install -D -m 0644 "${WORKDIR}/tf-headers-dl/tensorflow-${TF_HEADERS_TAG}-${key}-${dst##*/}" "${TF_HEADERS_DIR}/${dst}"
    done
}

do_install() {
    # C++ runtime, with SONAME symlinks
    install -d ${D}${libdir}
    install -m 0755 ${B}/libtensorflow-lite.so ${D}${libdir}/libtensorflow-lite.so.${PV}
    ln -sf libtensorflow-lite.so.${PV} ${D}${libdir}/libtensorflow-lite.so.${LITERT_MAJOR}
    ln -sf libtensorflow-lite.so.${PV} ${D}${libdir}/libtensorflow-lite.so

    # Shared libraries of the bundled dependencies (abseil, farmhash, cpuinfo, ...)
    find ${B} -name "*.so*" -not -name "libtensorflow-lite.so*" -not -name "_pywrap_*" \
        -type f -exec install -m 0755 {} ${D}${libdir} \;

    # Headers, preserving the tflite/ include layout
    install -d ${D}${includedir}/tflite
    (cd ${OECMAKE_SOURCEPATH} && cp --parents $(find . -name "*.h") ${D}${includedir}/tflite)

    # ai_edge_litert Python package, same module layout as the PyPI wheel.
    # The CMake target keeps its historical name; the pybind11 module, and so
    # the file interpreter.py imports, is _pywrap_litert_interpreter_wrapper.
    pkgdir=${D}${PYTHON_SITEPACKAGES_DIR}/ai_edge_litert
    install -d $pkgdir
    install -m 0644 ${OECMAKE_SOURCEPATH}/python/interpreter.py $pkgdir/
    install -m 0644 ${OECMAKE_SOURCEPATH}/python/metrics/metrics_interface.py $pkgdir/
    install -m 0644 ${OECMAKE_SOURCEPATH}/python/metrics/metrics_portable.py $pkgdir/
    install -m 0755 ${B}/_pywrap_tensorflow_interpreter_wrapper.so $pkgdir/_pywrap_litert_interpreter_wrapper.so
    echo "__version__ = '${PV}'" > $pkgdir/__init__.py
}

PACKAGES = "python3-ai-edge-litert ${PN} ${PN}-dev ${PN}-dbg"
FILES:python3-ai-edge-litert = "${PYTHON_SITEPACKAGES_DIR}/ai_edge_litert"
RDEPENDS:python3-ai-edge-litert = "${PN} python3-core python3-ctypes python3-numpy"
FILES:${PN} += "${libdir}/*.so*"
FILES:${PN}-dev = "${includedir}/tflite"
INSANE_SKIP:${PN} = "dev-so"

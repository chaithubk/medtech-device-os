DESCRIPTION = "TensorFlow Lite runtime with Python bindings"
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://LICENSE;md5=4158a261ca7f2525513e31ba9c50ae98"

PV = "2.14.0"
TF_MAJOR = "2"
# TFLite's CMake build pulls its third-party sources with FetchContent at
# configure time. Fetch them here instead, at the revisions TF v2.14 pins in
# tensorflow/lite/tools/cmake/modules/*.cmake, so every source goes through
# do_fetch (checksummed, mirrorable, in the SPDX output) and do_configure needs
# no network.
SRC_URI = " \
    git://github.com/tensorflow/tensorflow.git;protocol=https;branch=v2.14;nobranch=1;name=tensorflow \
    git://github.com/abseil/abseil-cpp.git;protocol=https;nobranch=1;name=abseil;destsuffix=tflite-deps/abseil-cpp \
    git://gitlab.com/libeigen/eigen.git;protocol=https;nobranch=1;name=eigen;destsuffix=tflite-deps/eigen \
    git://github.com/google/farmhash.git;protocol=https;nobranch=1;name=farmhash;destsuffix=tflite-deps/farmhash \
    git://github.com/google/flatbuffers.git;protocol=https;nobranch=1;name=flatbuffers;destsuffix=tflite-deps/flatbuffers \
    git://github.com/google/gemmlowp.git;protocol=https;nobranch=1;name=gemmlowp;destsuffix=tflite-deps/gemmlowp \
    git://github.com/pytorch/cpuinfo.git;protocol=https;nobranch=1;name=cpuinfo;destsuffix=tflite-deps/cpuinfo \
    git://github.com/jax-ml/ml_dtypes.git;protocol=https;nobranch=1;name=mldtypes;destsuffix=tflite-deps/ml_dtypes \
    git://github.com/google/ruy.git;protocol=https;nobranch=1;name=ruy;destsuffix=tflite-deps/ruy \
    git://github.com/google/pthreadpool.git;protocol=https;nobranch=1;name=pthreadpool;destsuffix=tflite-deps/pthreadpool \
    git://github.com/Maratyszcza/FXdiv.git;protocol=https;nobranch=1;name=fxdiv;destsuffix=tflite-deps/FXdiv \
    https://storage.googleapis.com/mirror.tensorflow.org/github.com/petewarden/OouraFFT/archive/v1.0.tar.gz;name=fft2d;downloadfilename=oourafft-v1.0.tar.gz;subdir=tflite-deps \
    https://storage.googleapis.com/mirror.tensorflow.org/github.com/intel/ARM_NEON_2_x86_SSE/archive/a15b489e1222b2087007546b4912e21293ea86ff.tar.gz;name=neon2sse;downloadfilename=neon2sse-a15b489e.tar.gz;subdir=tflite-deps \
"

SRCREV_FORMAT = "tensorflow"
SRCREV_tensorflow = "4dacf3f368eb7965e9b5c3bbdd5193986081c3b2"
SRCREV_abseil = "b971ac5250ea8de900eae9f95e06548d14cd95fe"
SRCREV_eigen = "0b51f763cbbd0ed08168f88972724329f0375498"
SRCREV_farmhash = "0d859a811870d10f53a594927d0d0b97573ad06d"
# flatbuffers.cmake pins the v23.5.26 tag; this is the commit it points to.
SRCREV_flatbuffers = "0100f6a5779831fa7a651e4b67ef389a8752bd9b"
SRCREV_gemmlowp = "e844ffd17118c1e17d94e1ba4354c075a4577b88"
SRCREV_cpuinfo = "3dc310302210c1891ffcfb12ae67b11a3ad3a150"
SRCREV_mldtypes = "5b9fc9ad978757654843f4a8d899715dbea30e88"
SRCREV_ruy = "3286a34cc8de6149ac6844107dfdffac91531e72"
# tensorflow/lite/cmake/DownloadPThreadPool.cmake (repo moved to google/).
SRCREV_pthreadpool = "545ebe9f225aec6dca49109516fac02e973a3de2"
# pthreadpool clones FXdiv at master unless FXDIV_SOURCE_DIR is set; this is
# the revision tensorflow/workspace2.bzl pins.
SRCREV_fxdiv = "63058eff77e11aa15bf531df5dd34395ec3017c8"
SRC_URI[fft2d.sha256sum] = "5f4dabc2ae21e1f537425d58a49cdca1c49ea11db0d6271e2a4b27e9697548eb"
SRC_URI[neon2sse.sha256sum] = "019fbc7ec25860070a1d90e12686fc160cfb33e22aa063c80f52b363f1361e9d"

S = "${WORKDIR}/git"
TFLITE_DEPS = "${WORKDIR}/tflite-deps"
OECMAKE_SOURCEPATH = "${S}/tensorflow/lite"

# Inherit setuptools3 before cmake to ensure CMake manages the C++ compilation
# and we manually trigger the Python packaging task
inherit setuptools3 cmake python3native python3-dir

# Tell setuptools where to find the setup.py we assemble in do_compile
SETUPTOOLS_SETUP_PATH = "${B}"

# Explicit target-side dependencies to populate the RECIPE_SYSROOT with headers
DEPENDS = " \
    zlib \
    flatbuffers \
    flatbuffers-native \
    abseil-cpp \
    python3 \
    python3-numpy \
    python3-pybind11 \
    python3-numpy-native \
    python3-pybind11-native \
    python3-wheel-native \
    ninja-native \
"

# Explicitly target the C++ core and the Python wrapper shared object
OECMAKE_TARGET_COMPILE = "tensorflow-lite _pywrap_tensorflow_interpreter_wrapper"

# ARCHITECTURAL FIX: Use RECIPE_SYSROOT to pass absolute paths for cross-compilation
EXTRA_OECMAKE = " \
    -DTFLITE_ENABLE_RUY=ON \
    -DTFLITE_ENABLE_XNNPACK=OFF \
    -DBUILD_SHARED_LIBS=ON \
    -DTFLITE_BUILD_SHARED_LIB=ON \
    -DCMAKE_BUILD_TYPE=Release \
    -DFETCHCONTENT_FULLY_DISCONNECTED=ON \
    -DFETCHCONTENT_SOURCE_DIR_ABSEIL-CPP=${TFLITE_DEPS}/abseil-cpp \
    -DFETCHCONTENT_SOURCE_DIR_EIGEN=${TFLITE_DEPS}/eigen \
    -DFETCHCONTENT_SOURCE_DIR_FARMHASH=${TFLITE_DEPS}/farmhash \
    -DFETCHCONTENT_SOURCE_DIR_FFT2D=${TFLITE_DEPS}/OouraFFT-1.0 \
    -DFETCHCONTENT_SOURCE_DIR_FLATBUFFERS=${TFLITE_DEPS}/flatbuffers \
    -DFETCHCONTENT_SOURCE_DIR_GEMMLOWP=${TFLITE_DEPS}/gemmlowp \
    -DFETCHCONTENT_SOURCE_DIR_NEON2SSE=${TFLITE_DEPS}/ARM_NEON_2_x86_SSE-a15b489e1222b2087007546b4912e21293ea86ff \
    -DFETCHCONTENT_SOURCE_DIR_CPUINFO=${TFLITE_DEPS}/cpuinfo \
    -DFETCHCONTENT_SOURCE_DIR_ML_DTYPES=${TFLITE_DEPS}/ml_dtypes \
    -DFETCHCONTENT_SOURCE_DIR_RUY=${TFLITE_DEPS}/ruy \
    -DPTHREADPOOL_SOURCE_DIR=${TFLITE_DEPS}/pthreadpool \
    -DFXDIV_SOURCE_DIR=${TFLITE_DEPS}/FXdiv \
    -DTFLITE_VERSION_MAJOR=${TF_MAJOR} \
    -DPYTHON_TARGET_INCLUDE=${RECIPE_SYSROOT}${includedir}/${PYTHON_DIR} \
    -DNUMPY_TARGET_INCLUDE=${RECIPE_SYSROOT}${PYTHON_SITEPACKAGES_DIR}/numpy/core/include \
    -DPYBIND11_TARGET_INCLUDE=${RECIPE_SYSROOT}${PYTHON_SITEPACKAGES_DIR}/pybind11/include \
"

do_configure:prepend() {
    # 1. Fix the Fortran compiler detection error common in Poky
    unset FC 
    
    # 2. Patch the hardcoded license check as identified in initial research
    sed -i 's/^set(OVERRIDABLE_FETCH_CONTENT_LICENSE_CHECK ON)/set(OVERRIDABLE_FETCH_CONTENT_LICENSE_CHECK OFF)/' ${OECMAKE_SOURCEPATH}/CMakeLists.txt

    # 3. THE SURGICAL FIX FOR PARSE ERROR:
    # Instead of 'sed', we append valid CMake code to the end of the file.
    # This ensures the Python wrapper sees the headers without breaking early commands.
    echo "if(TARGET _pywrap_tensorflow_interpreter_wrapper)" >> ${OECMAKE_SOURCEPATH}/CMakeLists.txt
    echo "  target_include_directories(_pywrap_tensorflow_interpreter_wrapper PUBLIC \${PYTHON_TARGET_INCLUDE} \${NUMPY_TARGET_INCLUDE} \${PYBIND11_TARGET_INCLUDE})" >> ${OECMAKE_SOURCEPATH}/CMakeLists.txt
    echo "endif()" >> ${OECMAKE_SOURCEPATH}/CMakeLists.txt
}

do_compile:append() {
    # 1. Prepare environment variables and extract version
    TENSORFLOW_LITE_DIR="${S}/tensorflow/lite"
    TENSORFLOW_VERSION=$(grep "_VERSION = " "${S}/tensorflow/tools/pip_package/setup.py" | cut -d= -f2 | sed "s/[ '-]//g")
    
    # 2. Assemble the Python package structure in the build directory
    mkdir -p "${B}/tflite_runtime"
    cp -r "${TENSORFLOW_LITE_DIR}/python/interpreter_wrapper" "${B}"
    cp "${TENSORFLOW_LITE_DIR}/tools/pip_package/setup_with_binary.py" "${B}/setup.py"
    cp "${TENSORFLOW_LITE_DIR}/python/interpreter.py" "${B}/tflite_runtime"
    # interpreter.py imports these two at module load (as the upstream pip build ships them)
    cp "${TENSORFLOW_LITE_DIR}/python/metrics/metrics_interface.py" "${TENSORFLOW_LITE_DIR}/python/metrics/metrics_portable.py" "${B}/tflite_runtime"
    
    # 3. Initialize the package and include the built C++ wrapper
    echo "__version__ = '${TENSORFLOW_VERSION}'" >> "${B}/tflite_runtime/__init__.py"
    cp "${B}/_pywrap_tensorflow_interpreter_wrapper.so" "${B}/tflite_runtime"
    
    # 4. Export variables required by TFLite's internal setup tool
    export PACKAGE_VERSION="${TENSORFLOW_VERSION}"
    export PROJECT_NAME="tflite_runtime"
    
    # 5. Manually trigger the Python compilation task
    setuptools3_do_compile
}

do_install() {
    # Install Shared Library with SONAME symlinks
    install -d ${D}${libdir}
    install -m 0755 ${B}/libtensorflow-lite.so ${D}${libdir}/libtensorflow-lite.so.${PV}
    ln -sf libtensorflow-lite.so.${PV} ${D}${libdir}/libtensorflow-lite.so.${TF_MAJOR}
    ln -sf libtensorflow-lite.so.${PV} ${D}${libdir}/libtensorflow-lite.so

    # Install Transitive Dependencies (Fixes farmhash, cpuinfo, etc. QA issues) [User History]
    find ${B} -name "*.so*" -not -name "libtensorflow-lite.so*" -type f -exec install -m 0755 {} ${D}${libdir} \;

    # Install Headers preserving directory structure
    install -d ${D}${includedir}/tensorflow/lite
    cd ${S}/tensorflow/lite
    cp --parents $(find . -name "*.h") ${D}${includedir}/tensorflow/lite

    # Install Python module into system site-packages
    install -d ${D}${PYTHON_SITEPACKAGES_DIR}/tflite_runtime
    cp -r ${B}/tflite_runtime/* ${D}${PYTHON_SITEPACKAGES_DIR}/tflite_runtime/
}

# Explicitly set package splitting for target builds
PACKAGES = "python3-tensorflow-lite ${PN} ${PN}-dev ${PN}-dbg"
FILES:python3-tensorflow-lite = "${PYTHON_SITEPACKAGES_DIR}/tflite_runtime"
RDEPENDS:python3-tensorflow-lite = "python3-numpy python3-ctypes python3-core"
RPROVIDES:python3-tensorflow-lite = "python3-tensorflow-lite"
FILES:${PN} += "${libdir}/*.so*"
FILES:${PN}-dev = "${includedir}/tensorflow"
INSANE_SKIP:${PN} = "dev-so"

DESCRIPTION = "MedTech Edge Analytics - Sepsis detection service"
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10"
PV = "2.7.0"

inherit systemd

# v2.7.0: loads models through ai_edge_litert (LiteRT, ADR-007); contract pin v3.0.1 as v2.6.1
SRCREV = "9829151d52a6ff5c35c7e794008be882c38d6ebc"
SRC_URI = " \
    git://github.com/chaithubk/medtech-edge-analytics.git;protocol=https;branch=main \
    file://medtech-edge-analytics.service \
    file://edge-analytics.env \
"

S = "${WORKDIR}/git"

# python3-ai-edge-litert: LiteRT interpreter from recipes-support/litert (ADR-007)
RDEPENDS:${PN} = " \
    python3-core \
    python3-fastjsonschema \
    python3-numpy \
    python3-paho-mqtt \
    python3-pyyaml \
    python3-ai-edge-litert \
    medtech-system \
"

SYSTEMD_SERVICE:${PN} = "medtech-edge-analytics.service"
SYSTEMD_AUTO_ENABLE:${PN} = "enable"

do_install() {
    # Install the runtime only: the service package (src/) and the vendored
    # contract metadata it resolves relative to the repo root (contracts/).
    # Training scripts, tests and CI tooling stay out of the image; they pull
    # in interpreters (e.g. /bin/bash for train_model.sh) the image does not ship.
    install -d ${D}/opt/medtech/edge-analytics
    cp -r ${S}/src ${S}/contracts ${D}/opt/medtech/edge-analytics/
    find ${D}/opt/medtech/edge-analytics -name "*.py" -exec chmod 0755 {} \;

    # Install Model (Matches MODEL_PATH in .env)
    install -d ${D}/opt/medtech/models
    if [ -n "${@bb.utils.contains('MACHINE', 'qemuarm64', 'yes', '', d)}" ]; then
        if [ ! -f ${S}/models/sepsis_model_qemu.tflite ]; then
            echo "ERROR: sepsis_model_qemu.tflite not found in source repo at ${S}/models/sepsis_model_qemu.tflite" >&2
            exit 1
        fi
        install -m 0644 ${S}/models/sepsis_model_qemu.tflite ${D}/opt/medtech/models/
    else
        if [ ! -f ${S}/models/sepsis_model.tflite ]; then
            echo "ERROR: sepsis_model.tflite not found in source repo at ${S}/models/sepsis_model.tflite" >&2
            exit 1
        fi
        install -m 0644 ${S}/models/sepsis_model.tflite ${D}/opt/medtech/models/
    fi

    # Install Configuration and Systemd Unit
    install -d ${D}${sysconfdir}/medtech
    install -m 0644 ${WORKDIR}/edge-analytics.env ${D}${sysconfdir}/medtech/edge-analytics.env
    install -d ${D}${systemd_system_unitdir}
    install -m 0644 ${WORKDIR}/medtech-edge-analytics.service ${D}${systemd_system_unitdir}/medtech-edge-analytics.service
}

FILES:${PN} = " \
    /opt/medtech/edge-analytics \
    /opt/medtech/models \
    ${sysconfdir}/medtech/edge-analytics.env \
    ${systemd_system_unitdir}/medtech-edge-analytics.service \
"

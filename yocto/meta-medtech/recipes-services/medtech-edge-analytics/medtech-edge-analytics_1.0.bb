DESCRIPTION = "MedTech Edge Analytics - Sepsis detection service"
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10"
PV = "2.11.0"

inherit systemd

# v2.11.0: sepsis model v6. The model and src/ must come from the same commit.
SRCREV = "c0479c349c42b0a324fe9fed376fa51561147a49"
SRC_URI = " \
    git://github.com/chaithubk/medtech-edge-analytics.git;protocol=https;branch=refactor/contract-schema-source \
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

    # Install the model (MODEL_PATH in edge-analytics.env) and its README, which
    # credits the public training data as its license asks.
    install -d ${D}/opt/medtech/models
    install -m 0644 ${S}/models/sepsis_model.tflite ${S}/models/README.md ${D}/opt/medtech/models/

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

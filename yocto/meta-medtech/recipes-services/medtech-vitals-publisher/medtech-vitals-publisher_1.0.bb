DESCRIPTION = "MedTech Vitals Publisher - MQTT vital signs publisher"
SUMMARY = "Publishes patient vital signs over MQTT"
HOMEPAGE = "https://github.com/chaithubk/medtech-vitals-publisher"
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10"
PV = "2.4.0"

inherit systemd

# v2.4.0: ADR 0003 version rule, contract v3.0.1 (matches medtech-platform docker-compose.yml)
SRCREV = "ca23e96755b6dd6de0b175c4b66e8320a651742c"
SRC_URI = " \
    git://github.com/chaithubk/medtech-vitals-publisher.git;protocol=https;branch=main \
    file://vitals-publisher.service \
    file://vitals-publisher.env \
"

S = "${WORKDIR}/git"

RDEPENDS:${PN} = " \
    python3 \
    python3-paho-mqtt \
    python3-fastjsonschema \
    medtech-system \
"

SYSTEMD_SERVICE:${PN} = "medtech-vitals-publisher.service"
SYSTEMD_AUTO_ENABLE:${PN} = "enable"

do_install() {
    # Install application, excluding VCS metadata and non-runtime artifacts
    install -d ${D}/opt/medtech/vitals-publisher
    (
        cd ${S}
        tar --exclude-vcs \
            --exclude='__pycache__' \
            --exclude='*.pyc' \
            --exclude='.pytest_cache' \
            -cf - .
    ) | (
        cd ${D}/opt/medtech/vitals-publisher
        tar --no-same-owner -xf -
    )

    # Make all Python files executable (entry points and helpers)
    find ${D}/opt/medtech/vitals-publisher -name "*.py" -exec chmod 0755 {} \;

    # Install environment configuration
    install -d ${D}${sysconfdir}/medtech
    install -m 0644 ${WORKDIR}/vitals-publisher.env ${D}${sysconfdir}/medtech/vitals-publisher.env

    # Install systemd service
    install -d ${D}${systemd_system_unitdir}
    install -m 0644 ${WORKDIR}/vitals-publisher.service ${D}${systemd_system_unitdir}/medtech-vitals-publisher.service

}

FILES:${PN} = " \
    /opt/medtech/vitals-publisher \
    ${sysconfdir}/medtech/vitals-publisher.env \
    ${systemd_system_unitdir}/medtech-vitals-publisher.service \
"

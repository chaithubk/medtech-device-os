DESCRIPTION = "MedTech Vitals Publisher - MQTT vital signs publisher"
SUMMARY = "Publishes patient vital signs over MQTT"
HOMEPAGE = "https://github.com/chaithubk/medtech-vitals-publisher"
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10"
PV = "2.5.0"

inherit systemd

# Candidate: medtech-vitals-publisher PR 65, no schema copy in the service repo.
SRCREV = "58482a6bf76bd1b8f8f9f1521b200e7e022b6cfd"
SRC_URI = " \
    git://github.com/chaithubk/medtech-vitals-publisher.git;protocol=https;branch=refactor/contract-schema-source \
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

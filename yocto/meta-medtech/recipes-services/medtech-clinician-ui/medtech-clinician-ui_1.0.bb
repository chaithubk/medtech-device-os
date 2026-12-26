DESCRIPTION = "MedTech Clinician UI - web dashboard (MQTT subscriber + HTTP/SSE)"
SUMMARY = "Python service that renders patient vitals to a browser over Server-Sent Events"
HOMEPAGE = "https://github.com/chaithubk/medtech-clinician-ui"
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10"
# v3.7.0: reports its health to the systemd watchdog (matches medtech-platform docker-compose.yml).
PV = "3.7.0"

inherit systemd allarch

SRCREV = "21a2f1131af63e3063b501494f602a1b3e2c987f"
SRC_URI = " \
    git://github.com/chaithubk/medtech-clinician-ui.git;protocol=https;branch=refactor/contract-schema-source \
    file://clinician-ui.service \
    file://clinician-ui.env \
    file://medtech-bedside-user \
    file://medtech-clinician-ui.tmpfiles \
"

S = "${WORKDIR}/git"

# Pure Python: nothing to configure or compile, no build-time DEPENDS.
do_configure[noexec] = "1"
do_compile[noexec] = "1"

# Adds no recipes to the image. python3-unixadmin holds getpass, used to add users.
RDEPENDS:${PN} = " \
    python3 \
    python3-paho-mqtt \
    python3-fastjsonschema \
    python3-unixadmin \
    medtech-system \
"

SYSTEMD_SERVICE:${PN} = "medtech-clinician-ui.service"
SYSTEMD_AUTO_ENABLE:${PN} = "enable"

do_install() {
    install -d ${D}/opt/medtech/clinician-ui/clinician_ui/static
    install -m 0644 ${S}/clinician_ui/*.py ${D}/opt/medtech/clinician-ui/clinician_ui/
    install -m 0644 ${S}/clinician_ui/static/* ${D}/opt/medtech/clinician-ui/clinician_ui/static/

    install -d ${D}${sysconfdir}/medtech
    install -m 0644 ${WORKDIR}/clinician-ui.env ${D}${sysconfdir}/medtech/clinician-ui.env

    install -d ${D}${systemd_system_unitdir}
    install -m 0644 ${WORKDIR}/clinician-ui.service ${D}${systemd_system_unitdir}/medtech-clinician-ui.service

    install -d ${D}${sbindir} ${D}${sysconfdir}/tmpfiles.d
    install -m 0755 ${WORKDIR}/medtech-bedside-user ${D}${sbindir}/medtech-bedside-user
    install -m 0644 ${WORKDIR}/medtech-clinician-ui.tmpfiles ${D}${sysconfdir}/tmpfiles.d/medtech-clinician-ui.conf
}

FILES:${PN} = " \
    /opt/medtech/clinician-ui \
    ${sysconfdir}/medtech/clinician-ui.env \
    ${sysconfdir}/tmpfiles.d/medtech-clinician-ui.conf \
    ${sbindir}/medtech-bedside-user \
    ${systemd_system_unitdir}/medtech-clinician-ui.service \
"
CONFFILES:${PN} = "${sysconfdir}/medtech/clinician-ui.env"

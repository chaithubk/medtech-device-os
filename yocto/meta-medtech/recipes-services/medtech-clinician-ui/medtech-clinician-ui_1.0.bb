DESCRIPTION = "MedTech Clinician UI - web dashboard (MQTT subscriber + HTTP/SSE)"
SUMMARY = "Python service that renders patient vitals to a browser over Server-Sent Events"
HOMEPAGE = "https://github.com/chaithubk/medtech-clinician-ui"
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10"
# v3.4.0: risk only for the patient on screen, bad payloads dropped (matches medtech-platform docker-compose.yml).
PV = "3.4.0"

inherit systemd allarch

SRCREV = "14abd9bae94f82e35ea7187c2f8d4453da4721bd"
SRC_URI = " \
    git://github.com/chaithubk/medtech-clinician-ui.git;protocol=https;branch=main \
    file://clinician-ui.service \
    file://clinician-ui.env \
"

S = "${WORKDIR}/git"

# Pure Python: nothing to configure or compile, no build-time DEPENDS.
do_configure[noexec] = "1"
do_compile[noexec] = "1"

# Same runtime set medtech-vitals-publisher already ships; adds no recipes to the image.
RDEPENDS:${PN} = " \
    python3 \
    python3-paho-mqtt \
    python3-fastjsonschema \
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
}

FILES:${PN} = " \
    /opt/medtech/clinician-ui \
    ${sysconfdir}/medtech/clinician-ui.env \
    ${systemd_system_unitdir}/medtech-clinician-ui.service \
"
CONFFILES:${PN} = "${sysconfdir}/medtech/clinician-ui.env"

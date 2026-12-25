DESCRIPTION = "MedTech cloud bridge - forwards vitals, predictions and alarm events to medtech-telemetry-cloud"
SUMMARY = "One-way MQTT bridge from the device broker to the cloud over TLS, off until connected"
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10"

inherit systemd allarch

SRC_URI = " \
    file://medtech-cloud \
    file://medtech-cloud-bridge.service \
"

S = "${WORKDIR}"

do_configure[noexec] = "1"
do_compile[noexec] = "1"

# Second instance of the broker binary the image already ships; adds no recipes.
RDEPENDS:${PN} = "mosquitto"

SYSTEMD_SERVICE:${PN} = "medtech-cloud-bridge.service"
SYSTEMD_AUTO_ENABLE:${PN} = "enable"

do_install() {
    install -d ${D}${sbindir}
    install -m 0755 ${WORKDIR}/medtech-cloud ${D}${sbindir}/medtech-cloud
    install -d ${D}${systemd_system_unitdir}
    install -m 0644 ${WORKDIR}/medtech-cloud-bridge.service ${D}${systemd_system_unitdir}/medtech-cloud-bridge.service
}

FILES:${PN} = " \
    ${sbindir}/medtech-cloud \
    ${systemd_system_unitdir}/medtech-cloud-bridge.service \
"

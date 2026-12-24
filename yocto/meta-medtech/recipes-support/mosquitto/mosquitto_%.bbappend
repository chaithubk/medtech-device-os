# MedTech MQTT broker configuration
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

SRC_URI += " \
    file://mosquitto.conf \
    file://medtech.acl \
    file://medtech-mqtt-provision \
    file://medtech-mqtt-provision.service \
    file://mosquitto-no-watchdog.conf \
"

inherit systemd

SYSTEMD_SERVICE:${PN} = "mosquitto.service medtech-mqtt-provision.service"
SYSTEMD_AUTO_ENABLE:${PN} = "enable"

# Install over the stock mosquitto.conf. The previous conf.d drop-in was never
# loaded: the stock file leaves include_dir commented out.
do_install:append() {
    install -m 0644 ${WORKDIR}/mosquitto.conf ${D}${sysconfdir}/mosquitto/mosquitto.conf
    install -m 0644 ${WORKDIR}/medtech.acl ${D}${sysconfdir}/mosquitto/medtech.acl
    install -d ${D}${libexecdir}/medtech
    install -m 0755 ${WORKDIR}/medtech-mqtt-provision ${D}${libexecdir}/medtech/mqtt-provision
    install -d ${D}${systemd_system_unitdir}
    install -m 0644 ${WORKDIR}/medtech-mqtt-provision.service ${D}${systemd_system_unitdir}/medtech-mqtt-provision.service
    install -d ${D}${systemd_system_unitdir}/mosquitto.service.d
    install -m 0644 ${WORKDIR}/mosquitto-no-watchdog.conf ${D}${systemd_system_unitdir}/mosquitto.service.d/10-medtech-no-watchdog.conf
}

FILES:${PN} += " \
    ${sysconfdir}/mosquitto/medtech.acl \
    ${libexecdir}/medtech \
    ${systemd_system_unitdir}/medtech-mqtt-provision.service \
    ${systemd_system_unitdir}/mosquitto.service.d \
"

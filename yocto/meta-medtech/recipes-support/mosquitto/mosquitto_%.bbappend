# MedTech MQTT broker configuration
FILESEXTRAPATHS:prepend := "${THISDIR}/files:"

SRC_URI += " \
    file://mosquitto.conf \
"

inherit systemd

SYSTEMD_SERVICE:${PN} = "mosquitto.service"
SYSTEMD_AUTO_ENABLE:${PN} = "enable"

# Install over the stock mosquitto.conf. The previous conf.d drop-in was never
# loaded: the stock file leaves include_dir commented out.
do_install:append() {
    install -m 0644 ${WORKDIR}/mosquitto.conf ${D}${sysconfdir}/mosquitto/mosquitto.conf
}

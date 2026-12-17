SUMMARY = "MedTech developer image: core-image-medtech with open console and SSH login"
DESCRIPTION = "Development-only variant for QEMU and bench work. Never released: \
scripts/verify-release-package.sh rejects any bundle built from it."
LICENSE = "MIT"
LIC_FILES_CHKSUM = "file://${COREBASE}/meta/COPYING.MIT;md5=3da9cfbcb788c80a0384361b4de20420"

require recipes-image/core-image-medtech/core-image-medtech.bb

MEDTECH_IMAGE_NAME = "core-image-medtech-dev"

# Root with an empty password, on the serial console and over SSH
# (QEMU forwards SSH on 127.0.0.1:2222 only). The release image keeps root
# locked and SSH key-only as medadmin.
IMAGE_FEATURES += "empty-root-password allow-empty-password allow-root-login"
EXTRA_USERS_PARAMS:append = " usermod -p '' root; "

# No first-boot SSH key wizard: it holds the console until a key is entered.
IMAGE_INSTALL:remove = "firstboot-ssh-setup"

# Diagnostics built from recipes the image already uses (no extra compile).
MEDTECH_DEV_PKGS = "mosquitto-clients systemd-analyze"
PACKAGE_EXCLUDE:remove = "${MEDTECH_DEV_PKGS}"
IMAGE_INSTALL:append = " ${MEDTECH_DEV_PKGS}"

# sshd reads sshd_config.d in order and keeps the first value, so this drop-in
# overrides the key-only policy in 10-medtech-dev.conf for this image only.
ROOTFS_POSTPROCESS_COMMAND += "medtech_dev_sshd_open; medtech_dev_no_watchdog; medtech_dev_broker_login; "
medtech_dev_sshd_open() {
    install -d ${IMAGE_ROOTFS}${sysconfdir}/ssh/sshd_config.d
    cat > ${IMAGE_ROOTFS}${sysconfdir}/ssh/sshd_config.d/05-medtech-dev-image.conf << EOF
# core-image-medtech-dev only. Never present in a release image.
PermitRootLogin yes
PasswordAuthentication yes
PermitEmptyPasswords yes
EOF
}

# A debugger or a paused process would trip WatchdogSec and get the service
# killed mid-session, so the dev image turns the service watchdogs off.
medtech_dev_no_watchdog() {
    for u in vitals-publisher medtech-edge-analytics; do
        install -d ${IMAGE_ROOTFS}${sysconfdir}/systemd/system/$u.service.d
        printf '[Service]\nWatchdogSec=0\n' > ${IMAGE_ROOTFS}${sysconfdir}/systemd/system/$u.service.d/10-dev-no-watchdog.conf
    done
}

# Developer account on the broker: full access, no ACL limits. The login is written
# to root's mosquitto_sub/pub config on first boot, so `mosquitto_sub -t '#' -v` just works.
medtech_dev_broker_login() {
    printf '\n# core-image-medtech-dev only.\nuser dev\ntopic readwrite #\n' >> ${IMAGE_ROOTFS}${sysconfdir}/mosquitto/medtech.acl
}

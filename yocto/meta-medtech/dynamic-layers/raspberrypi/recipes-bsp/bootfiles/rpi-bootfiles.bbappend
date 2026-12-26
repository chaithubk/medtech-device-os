# The Broadcom licence allows redistribution only together with its own text.
do_deploy:append() {
    install -m 0644 ${S}/LICENCE.broadcom ${DEPLOYDIR}/${BOOTFILES_DIR_NAME}/
}

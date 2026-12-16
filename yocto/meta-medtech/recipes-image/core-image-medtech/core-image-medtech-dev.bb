SUMMARY = "MedTech developer image: core-image-medtech plus console login and debug tools"
DESCRIPTION = "Development-only variant for QEMU and bench work. Never released: \
scripts/verify-release-package.sh rejects any bundle that contains its packages."
LICENSE = "CLOSED"

require recipes-image/core-image-medtech/core-image-medtech.bb

MEDTECH_IMAGE_NAME = "core-image-medtech-dev"

# Debug tools (gdb, gdbserver, strace). medtech-image.bbclass removes tools-debug
# for the shipped image; this assignment replaces that remove list for dev only.
IMAGE_FEATURES:remove = "debug-tweaks dbg-pkgs dev-pkgs tools-profile tools-sdk"
IMAGE_FEATURES += "tools-debug empty-root-password"

# Serial-console root login with an empty password. SSH stays key-only as
# medadmin: the sshd drop-in keeps PermitRootLogin no and no password auth.
EXTRA_USERS_PARAMS:append = " usermod -p '' root; "

# Diagnostics the shipped image excludes on purpose.
MEDTECH_DEV_PKGS = "mosquitto-clients curl systemd-analyze"
PACKAGE_EXCLUDE:remove = "${MEDTECH_DEV_PKGS}"
IMAGE_INSTALL:append = " ${MEDTECH_DEV_PKGS}"

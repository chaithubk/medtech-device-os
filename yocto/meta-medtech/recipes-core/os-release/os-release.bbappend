# Product identity in /usr/lib/os-release, using the os-release(5) fields for
# image-based systems. ID is the distro (medtech); VERSION_ID and VERSION_CODENAME
# stay Poky's (DISTRO_VERSION, e.g. 5.0.22 scarthgap): they describe the base OS. The
# product release is IMAGE_VERSION (SemVer, set from the release tag) and the
# exact source is BUILD_ID (git commit of medtech-device-os).

OS_RELEASE_FIELDS:append = " VARIANT VARIANT_ID IMAGE_ID IMAGE_VERSION BUILD_ID HOME_URL"
OS_RELEASE_UNQUOTED_FIELDS:append = " IMAGE_ID"

VARIANT = "MedTech Device OS"
VARIANT_ID = "medtech"
IMAGE_ID = "core-image-medtech"
IMAGE_VERSION = "${MEDTECH_IMAGE_VERSION}"
BUILD_ID = "${MEDTECH_BUILD_ID}"
HOME_URL = "https://github.com/chaithubk/medtech-device-os"
PRETTY_NAME = "MedTech Device OS ${MEDTECH_IMAGE_VERSION} (${DISTRO_NAME} ${DISTRO_VERSION} ${DISTRO_CODENAME})"

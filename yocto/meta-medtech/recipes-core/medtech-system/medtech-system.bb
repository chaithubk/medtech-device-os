DESCRIPTION = "MedTech System Base - installs layout, users and base dependencies"
SUMMARY = "MedTech system base package"
LICENSE = "Apache-2.0"
LIC_FILES_CHKSUM = "file://${COMMON_LICENSE_DIR}/Apache-2.0;md5=89aea4e17d99a7cacdbeed46a0096b10"
PV = "3.2.0"

inherit systemd

# The medtech-telemetry-contract release that the services pin, set with PV and
# VITALS_CONTRACT_VERSION by scripts/update-services.py.
SRCREV = "cdb556eade005f11692324c87aee28f5bf9569ec"
SRC_URI = " \
    git://github.com/chaithubk/medtech-telemetry-contract.git;protocol=https;nobranch=1 \
    file://medtech-system.conf \
    file://medtech-contract-info \
    file://medtech-watchdog.conf \
"
VITALS_CONTRACT_VERSION = "v3.2.0"
VITALS_SCHEMA_FILE = "${VITALS_CONTRACT_VERSION}.json"

# Runtime dependencies shared by all medtech services
RDEPENDS:${PN} = " \
    python3 \
    mosquitto \
"

S = "${WORKDIR}/git"

do_install() {
    # Create medtech directory layout
    install -d ${D}/opt/medtech
    install -d ${D}/opt/medtech/models
    install -d ${D}/etc/medtech
    install -d ${D}${datadir}/medtech/contracts/vitals
    install -d ${D}${datadir}/medtech/contracts/predictions
    install -d ${D}${datadir}/medtech/contracts/alarms
    install -d ${D}${bindir}

    # Install pinned telemetry contract schema and canonical link
    # Since v2.1.0 the contract repo publishes a single canonical schema path.
    install -m 0644 ${S}/schemas/vitals/vitals.schema.json ${D}${datadir}/medtech/contracts/vitals/${VITALS_SCHEMA_FILE}
    ln -sf ${VITALS_SCHEMA_FILE} ${D}${datadir}/medtech/contracts/vitals/current.json
    # Default path read by vitals-publisher and edge-analytics when MEDTECH_VITALS_SCHEMA is unset.
    ln -sf ${VITALS_SCHEMA_FILE} ${D}${datadir}/medtech/contracts/vitals/vitals.schema.json
    printf "%s\n" "${VITALS_CONTRACT_VERSION}" > ${D}${datadir}/medtech/contracts/VITALS_CONTRACT_VERSION
    chmod 0644 ${D}${datadir}/medtech/contracts/VITALS_CONTRACT_VERSION

    # Single contract pin for the whole image (vitals and predictions are one versioned
    # unit). clinician-ui resolves its expected payload version from this file at runtime
    # (/usr/share/medtech/contracts/contract-pin.json); without it the dashboard reports
    # "Cannot resolve pinned contract version". Generated from the same tag and SRCREV as
    # the schemas installed above so the two cannot disagree.
    printf '{\n  "contract_repo": "chaithubk/medtech-telemetry-contract",\n  "tag": "%s",\n  "commit_sha": "%s"\n}\n' \
        "${VITALS_CONTRACT_VERSION}" "${SRCREV}" > ${D}${datadir}/medtech/contracts/contract-pin.json
    chmod 0644 ${D}${datadir}/medtech/contracts/contract-pin.json

    # Prediction contracts (medtech/predictions/sepsis and /status). Default
    # directory read by edge-analytics and clinician-ui.
    install -m 0644 ${S}/schemas/predictions/predictions.schema.json \
        ${S}/schemas/predictions/prediction-status.schema.json \
        ${D}${datadir}/medtech/contracts/predictions/

    # Alarm contracts (medtech/alarms/*). Without them clinician-ui reports alarm
    # monitoring as unavailable.
    install -m 0644 ${S}/schemas/alarms/alarm-state.schema.json \
        ${S}/schemas/alarms/alarm-event.schema.json \
        ${S}/schemas/alarms/alarm-ack.schema.json \
        ${D}${datadir}/medtech/contracts/alarms/

    # Install tmpfiles.d config to create /var/log/medtech at boot
    # (do NOT pre-create /var/volatile dirs — they must be empty in the image)
    install -d ${D}${sysconfdir}/tmpfiles.d
    install -m 0644 ${WORKDIR}/medtech-system.conf ${D}${sysconfdir}/tmpfiles.d/medtech-system.conf
    install -m 0755 ${WORKDIR}/medtech-contract-info ${D}${bindir}/medtech-contract-info

    install -d ${D}${sysconfdir}/systemd/system.conf.d
    install -m 0644 ${WORKDIR}/medtech-watchdog.conf ${D}${sysconfdir}/systemd/system.conf.d/10-medtech-watchdog.conf
}

FILES:${PN} = " \
    /opt/medtech \
    /etc/medtech \
    ${datadir}/medtech/contracts \
    ${bindir}/medtech-contract-info \
    ${sysconfdir}/tmpfiles.d/medtech-system.conf \
    ${sysconfdir}/systemd/system.conf.d/10-medtech-watchdog.conf \
"

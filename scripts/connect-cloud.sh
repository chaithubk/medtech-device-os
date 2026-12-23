#!/usr/bin/env bash
# Connect a running device to medtech-telemetry-cloud: copy the login that the cloud
# created over SSH and wait until the device has a connection.
#
#   (medtech-telemetry-cloud) scripts/deploy.sh --device
#   bash scripts/connect-cloud.sh ../medtech-telemetry-cloud/device-access/device
#   bash scripts/connect-cloud.sh --disconnect
#
# Options: --ssh-port N (default 2222), --user U (default medadmin; root on the dev
# image), --key FILE (SSH private key), --known-hosts FILE.
set -euo pipefail

PORT=2222
SSH_USER=medadmin
SSH_OPTS=(-o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new)
ACCESS=""
DISCONNECT=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ssh-port) PORT="$2"; shift 2 ;;
    --user) SSH_USER="$2"; shift 2 ;;
    --key) SSH_OPTS+=(-i "$2"); shift 2 ;;
    --known-hosts) SSH_OPTS+=(-o "UserKnownHostsFile=$2"); shift 2 ;;
    --disconnect) DISCONNECT=1; shift ;;
    -h|--help) sed -n '2,11p' "$0"; exit 0 ;;
    -*) echo "unknown option: $1" >&2; exit 2 ;;
    *) ACCESS="$1"; shift ;;
  esac
done

device() { ssh "${SSH_OPTS[@]}" -p "$PORT" "$SSH_USER@127.0.0.1" sudo /usr/sbin/medtech-cloud "$1"; }

if [[ $DISCONNECT -eq 1 ]]; then
  device disconnect
  echo "Disconnected. The login is deleted from the device."
  exit 0
fi

[[ -f "$ACCESS/cloud.env" && -f "$ACCESS/ca.crt" ]] || {
  echo "usage: connect-cloud.sh <medtech-telemetry-cloud>/device-access/device" >&2
  exit 2
}

tar -C "$ACCESS" -cf - cloud.env ca.crt | device connect
for _ in 1 2 3 4 5 6; do
  state="$(device status < /dev/null || true)"
  if [[ "$state" == connected ]]; then
    echo "Connected. The next reading appears on the cloud dashboard: http://localhost:3000"
    exit 0
  fi
  sleep 5
done
echo "The device is set up but has no connection to the cloud yet (${state:-no answer})." >&2
echo "Check that the cloud was deployed with --device, then see on the device:" >&2
echo "  sudo journalctl -u medtech-cloud-bridge" >&2
exit 1

#!/usr/bin/env bash
# Prove the cloud bridge is one-way: a cloud broker that misbehaves cannot publish to
# the device broker. Also checks that medtech-cloud refuses input that could change the
# bridge configuration. Runs the shipped medtech-cloud, mosquitto.conf and medtech.acl
# with the image's BusyBox against local brokers.
# Needs: mosquitto, mosquitto-clients, openssl, python3.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
MQ="$REPO/yocto/meta-medtech/recipes-support/mosquitto/files"
CLOUD="$REPO/yocto/meta-medtech/recipes-services/medtech-cloud-bridge/files/medtech-cloud"
WORK="$(mktemp -d)"
PORT="${PORT:-18840}"
CLOUD_PORT="${CLOUD_PORT:-18841}"
PIDS=()
trap 'kill "${PIDS[@]}" 2>/dev/null; rm -rf "$WORK"' EXIT

BB="${IMAGE_BUSYBOX:-$("$REPO/scripts/build-image-busybox.sh")}"
mkdir -p "$WORK/bin" "$WORK/access"
for a in $("$BB" --list); do ln -s "$BB" "$WORK/bin/$a"; done
ln -s "$(command -v mosquitto_passwd)" "$WORK/bin/mosquitto_passwd"
printf '#!/bin/sh\n' > "$WORK/bin/systemctl"
chmod +x "$WORK/bin/systemctl"
device() { env -i PATH="$WORK/bin" MEDTECH_CLOUD_DIR="$WORK/cloud" MEDTECH_MQTT_DIR="$WORK/mqtt" "$BB" sh "$CLOUD" "$@"; }
fail() { echo "FAIL: $1" >&2; tail -n 20 "$WORK"/*.log >&2 || true; exit 1; }

# The device broker as shipped, on a scratch port.
env -i PATH="$WORK/bin" MEDTECH_MQTT_DIR="$WORK/mqtt" MEDTECH_ACL_SRC="$MQ/medtech.acl" \
  MEDTECH_BROKER_USER="$(id -un)" "$BB" sh "$MQ/medtech-mqtt-provision"
sed -e "s#^listener .*#user $(id -un)\nlistener $PORT 127.0.0.1#" -e "s#/var/lib/medtech/mqtt#$WORK/mqtt#g" \
  -e '/^log_dest/d' "$MQ/mosquitto.conf" > "$WORK/device.conf"
mosquitto -c "$WORK/device.conf" > "$WORK/device.log" 2>&1 & PIDS+=($!)

# Access files as medtech-telemetry-cloud scripts/create-device-access.sh writes them.
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -days 1 -subj /CN=test \
  -addext subjectAltName=IP:127.0.0.1 -keyout "$WORK/server.key" -out "$WORK/access/ca.crt" 2> /dev/null
access() { # access ADDRESS PASSWORD
  printf 'CLOUD_ADDRESS=%s\nCLOUD_PORT=%s\nCLOUD_USERNAME=medtech-device\nCLOUD_PASSWORD=%s\n' "$1" "$CLOUD_PORT" "$2" \
    > "$WORK/access/cloud.env"
  tar -C "$WORK/access" -cf - cloud.env ca.crt
}
GOOD="$(printf 'a%.0s' {1..64})"

state="$(device status || true)"
[[ "$state" == off ]] || fail "status before connecting is '$state'"
for bad in "example.com|$GOOD" "127.0.0.1 x|$GOOD" "127.0.0.1|short" "127.0.0.1|$GOOD"$'\n'"CLOUD_PASSWORD=$GOOD"; do
  if access "${bad%%|*}" "${bad#*|}" | device connect 2> /dev/null; then fail "accepted: $bad"; fi
  [[ ! -e "$WORK/cloud/bridge.conf" ]] || fail "wrote a configuration for: $bad"
done
echo "ok   invalid access files are refused"

access 127.0.0.1 "$GOOD" | device connect
[[ "$(stat -c %a "$WORK/cloud/bridge.conf")" == 600 ]] || fail "bridge.conf is not private"

# A rogue cloud: accepts any login, records what it receives, then publishes vitals.
cat > "$WORK/rogue.py" <<'PY'
import socket, ssl, sys
port, cert, key = int(sys.argv[1]), sys.argv[2], sys.argv[3]
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(cert, key)
conn, _ = socket.create_server(("127.0.0.1", port)).accept()
conn = ctx.wrap_socket(conn, server_side=True)
conn.recv(4096)
conn.sendall(b"\x20\x02\x00\x00")
topic, body = b"medtech/vitals/latest", b"INJECTED"
packet = len(topic).to_bytes(2, "big") + topic + body
while data := conn.recv(4096):
    print("received", data, flush=True)
    conn.sendall(b"\x30" + bytes([len(packet)]) + packet)
    print("injected", flush=True)
PY
python3 "$WORK/rogue.py" "$CLOUD_PORT" "$WORK/access/ca.crt" "$WORK/server.key" > "$WORK/rogue.log" 2>&1 & PIDS+=($!)

mkdir "$WORK/run"
sed -e "s#^address 127.0.0.1:1883#address 127.0.0.1:$PORT#" -e "s#/run/medtech-cloud-bridge#$WORK/run#" \
  -e "s#/run/credentials/medtech-cloud-bridge.service#$WORK/cloud#" "$WORK/cloud/bridge.conf" > "$WORK/bridge.conf"
printf 'user %s\n' "$(id -un)" >> "$WORK/bridge-user.conf"
sed -i "1r $WORK/bridge-user.conf" "$WORK/bridge.conf"
sleep 1
mosquitto -v -c "$WORK/bridge.conf" > "$WORK/bridge.log" 2>&1 & PIDS+=($!)

pw() { cat "$WORK/mqtt/$1.pw"; }
mosquitto_sub -h 127.0.0.1 -p "$PORT" -u clinician-ui -P "$(pw clinician-ui)" -t 'medtech/#' -W 12 > "$WORK/bedside.out" 2> /dev/null & SUB=$!
sleep 3
mosquitto_pub -h 127.0.0.1 -p "$PORT" -u vitals-publisher -P "$(pw vitals-publisher)" -q 1 -t medtech/vitals/latest -m reading-1
mosquitto_pub -h 127.0.0.1 -p "$PORT" -u edge-analytics -P "$(pw edge-analytics)" -q 1 -t medtech/alarms/events -m event-1
mosquitto_pub -h 127.0.0.1 -p "$PORT" -u clinician-ui -P "$(pw clinician-ui)" -q 1 -t medtech/alarms/ack -m ack-1
sleep 1
wait "$SUB" || true

grep -q 'reading-1' "$WORK/rogue.log" || fail "the reading did not reach the cloud"
echo "ok   a device reading reaches the cloud over TLS"
grep -q 'event-1' "$WORK/rogue.log" || fail "the alarm event did not reach the cloud"
if grep -q 'ack-1' "$WORK/rogue.log"; then fail "an acknowledgement request left the device"; fi
echo "ok   an alarm event reaches the cloud, an acknowledgement request does not"
grep -q '^injected' "$WORK/rogue.log" && grep -q "Received PUBLISH from .*cloud" "$WORK/bridge.log" || fail "the rogue cloud did not publish"
[[ "$(sort "$WORK/bedside.out" | xargs)" == "ack-1 event-1 reading-1" ]] || fail "the bedside bus carries: $(cat "$WORK/bedside.out")"
echo "ok   vitals published by the cloud end do not reach the device broker"

device disconnect
[[ ! -e "$WORK/cloud" ]] || fail "disconnect left the login on the device"
echo "ok   disconnect deletes the login"

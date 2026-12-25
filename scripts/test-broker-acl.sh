#!/usr/bin/env bash
# Prove the shipped broker config enforces the single-writer rule.
# Runs the real provisioning script and mosquitto.conf/medtech.acl against a local
# mosquitto on a scratch port. Needs: mosquitto, mosquitto-clients (apt on CI).
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
MQ="$REPO/yocto/meta-medtech/recipes-support/mosquitto/files"
WORK="$(mktemp -d)"
PORT="${PORT:-18830}"
BROKER_PID=""
trap '[[ -n "$BROKER_PID" ]] && kill "$BROKER_PID" 2>/dev/null; [[ -n "${KEEP:-}" ]] || rm -rf "$WORK"; true' EXIT

# The image ships its own BusyBox (poky defconfig), not GNU coreutils. Distro BusyBox
# builds enable options the image lacks (head -c, od -A, base64, install), so build
# the image's one and run provisioning with PATH holding only its applets.
BB="${IMAGE_BUSYBOX:-$("$REPO/scripts/build-image-busybox.sh")}"
mkdir -p "$WORK/bin"
for a in $("$BB" --list); do ln -s "$BB" "$WORK/bin/$a"; done
ln -s "$(command -v mosquitto_passwd)" "$WORK/bin/mosquitto_passwd"
provision() {
  env -i PATH="$WORK/bin" MEDTECH_MQTT_DIR="$WORK/mqtt" MEDTECH_ACL_SRC="${1:-$MQ/medtech.acl}" \
    MEDTECH_BROKER_USER="$(id -un)" MEDTECH_ROOT_HOME="$WORK/root" "$BB" sh "$MQ/medtech-mqtt-provision"
}
provision
for f in "$WORK"/mqtt/*.pw; do
  [[ "$(wc -c < "$f")" -eq 65 ]] || { echo "FAIL: $f is not a 64-char password"; exit 1; }
done

# Dev image variant: the extra dev account must also provision and set up root's mosquitto_sub/pub.
cp "$MQ/medtech.acl" "$WORK/dev.acl"; printf '\nuser dev\ntopic readwrite #\n' >> "$WORK/dev.acl"
DEV_WORK="$WORK/devcheck"; mkdir -p "$DEV_WORK"
env -i PATH="$WORK/bin" MEDTECH_MQTT_DIR="$DEV_WORK/mqtt" MEDTECH_ACL_SRC="$WORK/dev.acl" \
  MEDTECH_BROKER_USER="$(id -un)" MEDTECH_ROOT_HOME="$DEV_WORK/root" "$BB" sh "$MQ/medtech-mqtt-provision"
grep -q '^-u dev$' "$DEV_WORK/root/.config/mosquitto_sub" || { echo "FAIL: dev login not written"; exit 1; }

# The broker drops privileges: its directory must be traversable, its files private and its own.
[[ "$(stat -c %a "$WORK/mqtt")" == 755 ]] || { echo "FAIL: broker dir mode $(stat -c %a "$WORK/mqtt"), want 755"; exit 1; }
for f in passwd acl; do
  [[ "$(stat -c %a "$WORK/mqtt/$f")" == 600 ]] || { echo "FAIL: $f mode $(stat -c %a "$WORK/mqtt/$f"), want 600"; exit 1; }
  [[ "$(stat -c %U "$WORK/mqtt/$f")" == "$(id -un)" ]] || { echo "FAIL: $f not owned by the broker user"; exit 1; }
done
[[ "$(stat -c %a "$WORK/mqtt/edge-analytics.pw")" == 600 ]] || { echo "FAIL: service password file not private"; exit 1; }

# Second run must be a no-op (passwords stay stable across reboots).
before="$(cksum < "$WORK/mqtt/passwd")"
provision
[[ "$before" == "$(cksum < "$WORK/mqtt/passwd")" ]] || { echo "FAIL: provisioning is not idempotent"; exit 1; }

sed -e "s#^listener .*#user $(id -un)\nlistener $PORT 127.0.0.1#" \
    -e "s#/var/lib/medtech/mqtt#$WORK/mqtt#g" \
    -e '/^log_dest/d;/^log_type/d' "$MQ/mosquitto.conf" > "$WORK/mosquitto.conf"
mosquitto -c "$WORK/mosquitto.conf" >"$WORK/broker.log" 2>&1 &
BROKER_PID=$!
sleep 1

pw() { cat "$WORK/mqtt/$1.pw"; }
fail=0

# delivered USER TOPIC: does a message USER publishes reach the read-everything UI account?
delivered() {
  local user="$1" topic="$2" out="$WORK/sub.out"
  : > "$out"
  mosquitto_sub -h 127.0.0.1 -p "$PORT" -u clinician-ui -P "$(pw clinician-ui)" -t 'medtech/#' -C 1 -W 3 > "$out" 2>/dev/null &
  local sp=$!
  sleep 0.5
  mosquitto_pub -h 127.0.0.1 -p "$PORT" -u "$user" -P "$(pw "$user")" -t "$topic" -m "from-$user" >/dev/null 2>&1 || true
  wait "$sp" 2>/dev/null || true
  grep -q "from-$user" "$out"
}

expect() { # expect allow|deny USER TOPIC
  local want="$1" user="$2" topic="$3" got=deny
  delivered "$user" "$topic" && got=allow
  if [[ "$got" == "$want" ]]; then echo "ok   $user -> $topic ($want)"; else echo "FAIL $user -> $topic: wanted $want, got $got"; fail=1; fi
}

expect allow vitals-publisher medtech/vitals/latest
expect allow vitals-publisher medtech/vitals/status
expect deny  vitals-publisher medtech/predictions/sepsis
expect allow edge-analytics   medtech/predictions/sepsis
expect allow edge-analytics   medtech/predictions/status
expect deny  edge-analytics   medtech/vitals/latest
expect allow edge-analytics   medtech/alarms/state
expect allow edge-analytics   medtech/alarms/events
expect deny  edge-analytics   medtech/alarms/ack
expect deny  clinician-ui     medtech/vitals/latest
expect deny  clinician-ui     medtech/predictions/sepsis
expect allow clinician-ui     medtech/alarms/ack
expect deny  clinician-ui     medtech/alarms/state
expect deny  clinician-ui     medtech/alarms/events
expect deny  vitals-publisher medtech/alarms/state
expect deny  cloud-bridge     medtech/alarms/ack
expect deny  cloud-bridge     medtech/alarms/events
expect deny  cloud-bridge     medtech/vitals/latest
expect deny  cloud-bridge     medtech/predictions/sepsis

# Edge must also receive acknowledgements and its own retained state.
for topic in medtech/alarms/ack medtech/alarms/state; do
  user=clinician-ui; [[ "$topic" == */state ]] && user=edge-analytics
  mosquitto_pub -h 127.0.0.1 -p "$PORT" -u "$user" -P "$(pw "$user")" -t "$topic" -m "to-edge" -r -q 1
  if [[ "$(mosquitto_sub -h 127.0.0.1 -p "$PORT" -u edge-analytics -P "$(pw edge-analytics)" -t "$topic" -C 1 -W 3 2>/dev/null)" == to-edge ]]; then
    echo "ok   edge-analytics reads $topic"
  else
    echo "FAIL edge-analytics cannot read $topic"; fail=1
  fi
done

if mosquitto_pub -h 127.0.0.1 -p "$PORT" -t medtech/vitals/latest -m anon -q 1 >/dev/null 2>&1; then
  echo "FAIL anonymous publish was accepted"; fail=1
else
  echo "ok   anonymous connection refused"
fi

[[ $fail == 0 ]] && echo "Broker ACL enforces single writer per topic." || exit 1

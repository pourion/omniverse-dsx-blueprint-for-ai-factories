#!/usr/bin/env bash
# Set up a TURN-over-TCP relay so WebRTC streaming works on cloud hosts whose
# NAT/firewall drops unsolicited inbound UDP (common on cloud VMs with 1:1 NAT,
# e.g. Nebius, and on hosts where only TCP ports can be opened).
#
# Symptom this fixes: the web client connects to signaling (TCP 49100) but the
# stream never starts, and the Kit log shows sessions dying ~16 s after the
# SDP exchange with:
#   "Got stop event while waiting for client connection"
# because the browser's media packets (to UDP streamPort 47998) never arrive.
#
# How it works: coturn listens on TCP only; the browser sends media to the
# relay over TCP (inbound TCP usually works), and coturn forwards it to Kit
# over local UDP. The web client is pointed at the relay via web/.env.local
# (VITE_TURN_* variables, consumed by web/src/main.tsx), which forces
# iceTransportPolicy: "relay".
#
# NOTE: do NOT use Kit's livestream `publicIp` setting for NAT traversal —
# omni.kit.livestream.app 9.0.0 emits corrupted SDP ICE candidates when it is
# set (binary garbage in the candidate address, breaking signaling).
#
# Usage: tools/setup_turn_relay.sh [LISTEN_PORT]
#   LISTEN_PORT defaults to 3480 (3478 is often taken by a system turnserver).
#   Make sure inbound TCP on LISTEN_PORT is allowed by your cloud firewall.

set -euo pipefail

PORT="${1:-3480}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if ! command -v turnserver >/dev/null 2>&1; then
    echo "ERROR: coturn is required. Install it with: sudo apt-get install -y coturn" >&2
    exit 1
fi

if pgrep -f "turnserver.*listening-port=$PORT" >/dev/null 2>&1; then
    echo "A turnserver already listens on port $PORT; stop it first or pick another port." >&2
    exit 1
fi

# Private IP of the default-route interface; coturn relays to Kit through it.
RELAY_IP="$(ip -4 route get 1.1.1.1 | awk '{for(i=1;i<=NF;i++) if ($i=="src") print $(i+1)}' | head -1)"
USERNAME="dsx"
PASSWORD="$(head -c 18 /dev/urandom | base64 | tr -dc 'a-zA-Z0-9' | head -c 24)"
LOG="${TMPDIR:-/tmp}/coturn-dsx.log"

nohup turnserver -n --log-file="$LOG" --simple-log --verbose \
    --listening-ip=0.0.0.0 --listening-port="$PORT" --no-udp \
    --relay-ip="$RELAY_IP" --fingerprint --lt-cred-mech \
    --user="$USERNAME:$PASSWORD" --realm=dsx.local \
    --no-tls --no-dtls --no-cli \
    --min-port=49160 --max-port=49400 >/dev/null 2>&1 &

sleep 1
if ! pgrep -f "turnserver.*listening-port=$PORT" >/dev/null 2>&1; then
    echo "ERROR: turnserver failed to start; check $LOG" >&2
    exit 1
fi
echo "coturn started: TCP :$PORT, relay ip $RELAY_IP, log $LOG"

# Point the web client at the relay (idempotent update of web/.env.local,
# which is gitignored so the generated credential stays local).
ENV_FILE="$ROOT/web/.env.local"
touch "$ENV_FILE"
grep -v '^VITE_TURN_' "$ENV_FILE" > "$ENV_FILE.tmp" || true
{
    cat "$ENV_FILE.tmp"
    echo "VITE_TURN_URL=turn:{host}:$PORT?transport=tcp"
    echo "VITE_TURN_USERNAME=$USERNAME"
    echo "VITE_TURN_CREDENTIAL=$PASSWORD"
} > "$ENV_FILE"
rm -f "$ENV_FILE.tmp"

echo "TURN config written to $ENV_FILE ({host} resolves to the ?server= host in the browser)."
echo "Restart the web dev server so Vite picks up the new env vars."
echo "Reminder: open inbound TCP $PORT in your cloud firewall/security group."

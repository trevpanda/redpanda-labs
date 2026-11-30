#!/bin/bash
# Pick two free public ports on the bore server (one for Kafka, one for the
# Schema Registry proxy) and save them in .env as BORE_KAFKA_PORT and
# BORE_REGISTRY_PORT. Creates .env from .env.example if it doesn't exist.
#
# Uses BORE_SERVER (default bore.pub) and picks from BORE_PORT_MIN to
# BORE_PORT_MAX, all read from .env. For your own bore server, set the range
# to match its --min-port/--max-port.
#
# bore.pub is shared by everyone who uses it, so before saving a port this
# script checks that nobody is using it: on a bore server, a port with no
# tunnel refuses connections, and a port with a tunnel accepts them. It also
# checks that bore.pub itself is reachable.
#
# A port can still be taken between this check and `docker compose up`. If a
# bore container keeps restarting with "port already in use", run this
# script again, then `docker compose up -d --force-recreate`, and update the
# shadow link with the new addresses from config/link-details.txt.
#
# Usage (from anywhere):
#   ./scripts/pick-tunnel-ports.sh          pick and save two free ports
#   ./scripts/pick-tunnel-ports.sh --check  check the ports already in .env
set -euo pipefail

cd "$(dirname "$0")/.."
[ -f .env ] || cp .env.example .env

# Read a setting from .env (the environment wins if it's set there).
env_value() { grep "^$1=" .env 2>/dev/null | tail -n1 | cut -d= -f2- || true; }

BORE_SERVER=${BORE_SERVER:-$(env_value BORE_SERVER)}
BORE_SERVER=${BORE_SERVER:-bore.pub}
BORE_PORT_MIN=${BORE_PORT_MIN:-$(env_value BORE_PORT_MIN)}
BORE_PORT_MIN=${BORE_PORT_MIN:-20000}
BORE_PORT_MAX=${BORE_PORT_MAX:-$(env_value BORE_PORT_MAX)}
BORE_PORT_MAX=${BORE_PORT_MAX:-59999}
# bore clients connect to the server's control port to open a tunnel.
BORE_CONTROL_PORT=7835
MAX_TRIES=20

command -v nc >/dev/null || { echo "nc (netcat) is required." >&2; exit 1; }

# Connection timeout flags. On macOS, nc's -w only limits idle time after
# connecting, so an attempt to a host that drops packets can hang
# indefinitely; -G sets the connect timeout there. Linux netcat-openbsd uses
# -w for both.
if [ "$(uname -s)" = "Darwin" ]; then
  NC_TIMEOUT=(-G 3 -w 3)
else
  NC_TIMEOUT=(-w 3)
fi

# True if something accepts connections on $BORE_SERVER:$1.
listening() { nc -z "${NC_TIMEOUT[@]}" "$BORE_SERVER" "$1" >/dev/null 2>&1; }

if ! listening "$BORE_CONTROL_PORT"; then
  echo "Can't reach $BORE_SERVER:$BORE_CONTROL_PORT within 3 seconds." >&2
  echo "Either the bore server is down, or your network blocks it (corporate networks," >&2
  echo "VPNs, and security agents often block unusual outbound ports). Try another" >&2
  echo "network, such as a phone hotspot, to tell which." >&2
  exit 1
fi

if [ "${1:-}" = "--check" ]; then
  status=0
  for name in BORE_KAFKA_PORT BORE_REGISTRY_PORT; do
    port=$(env_value "$name")
    if [ -z "$port" ]; then
      echo "$name: not set"
      status=1
    elif listening "$port"; then
      echo "$name=$port: in use (by this lab if it's running, otherwise by someone else)"
    else
      echo "$name=$port: free"
    fi
  done
  exit $status
fi

random_port() {
  echo $(( BORE_PORT_MIN + (RANDOM * 32768 + RANDOM) % (BORE_PORT_MAX - BORE_PORT_MIN + 1) ))
}

# Print a random port that's free on the bore server and isn't $1.
free_port() {
  local avoid=${1:-} port i
  for i in $(seq 1 "$MAX_TRIES"); do
    port=$(random_port)
    [ "$port" = "$avoid" ] && continue
    if listening "$port"; then
      echo "  bore.pub:$port is in use, trying another..." >&2
      continue
    fi
    echo "$port"
    return 0
  done
  echo "No free port found on $BORE_SERVER after $MAX_TRIES tries." >&2
  return 1
}

echo "Looking for free ports on $BORE_SERVER..."
kafka_port=$(free_port)
registry_port=$(free_port "$kafka_port")

set_var() {
  local name=$1 value=$2 tmp
  tmp=$(mktemp)
  grep -v "^${name}=" .env > "$tmp" || true
  echo "${name}=${value}" >> "$tmp"
  mv "$tmp" .env
}

set_var BORE_KAFKA_PORT "$kafka_port"
set_var BORE_REGISTRY_PORT "$registry_port"

echo "Saved to .env:"
echo "  Kafka:           $BORE_SERVER:$kafka_port"
echo "  Schema Registry: http://$BORE_SERVER:$registry_port"

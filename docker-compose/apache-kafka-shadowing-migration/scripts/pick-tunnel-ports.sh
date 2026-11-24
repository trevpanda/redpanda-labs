#!/bin/bash
# Pick two random public ports on bore.pub (one for Kafka, one for the
# Schema Registry proxy) and save them in .env as BORE_KAFKA_PORT and
# BORE_REGISTRY_PORT. Creates .env from .env.example if it doesn't exist.
#
# bore.pub is shared by everyone who uses it, so random ports make a
# collision unlikely. If bore reports that a port is taken, run this script
# again and restart the lab with `docker compose up -d`.
#
# Run from the lab directory: ./scripts/pick-tunnel-ports.sh
set -euo pipefail

cd "$(dirname "$0")/.."
[ -f .env ] || cp .env.example .env

pick() { echo $(( 20000 + (RANDOM * 32768 + RANDOM) % 40000 )); }

kafka_port=$(pick)
registry_port=$(pick)
while [ "$registry_port" = "$kafka_port" ]; do registry_port=$(pick); done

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
echo "  Kafka:           bore.pub:$kafka_port"
echo "  Schema Registry: http://bore.pub:$registry_port"

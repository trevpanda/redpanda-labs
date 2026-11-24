#!/bin/bash
# Register the lab's schemas in the source Karapace Schema Registry.
#
# Runs automatically on `docker compose up`, as the one-shot schema-init
# service (see scripts/init-schemas.sh). You can also rerun it by hand.
#
# Why not Redpanda Console: its "Create new schema" form checks
# compatibility against the subject's latest version before saving, and
# Karapace answers "Version -1 not found" for a subject that doesn't exist
# yet. So the schemas are registered here, through Karapace's REST API, and
# Console is used to browse them.
#
# Registers, in dependency order:
#   orders-value            Avro, versions 1 and 2, with BACKWARD compatibility
#   customers-value         Avro
#   shipping-value          Avro
#   warehouse-events-value  JSON Schema
#   inventory-location      Protobuf (referenced by inventory-events-value)
#   inventory-events-value  Protobuf, references inventory-location version 1
# and sets FULL_TRANSITIVE compatibility on shipping-value.
#
# The schema reference is Protobuf because Karapace (at least 5.0.3) rejects
# references on Avro schemas with "Schema references are not supported for
# 'AVRO' schema type".
#
# Safe to rerun: registering a schema that already exists returns its
# existing ID instead of creating a new version.
#
# To rerun by hand, you need curl and jq (brew install jq). Run from anywhere:
#   ./scripts/create-schemas.sh
# Set SR_URL to target a different registry (default http://localhost:8081).
set -euo pipefail

cd "$(dirname "$0")/.."

SR_URL="${SR_URL:-http://localhost:8081}"
CT="Content-Type: application/vnd.schemaregistry.v1+json"

command -v jq >/dev/null || { echo "jq is required (brew install jq)" >&2; exit 1; }

# POST or PUT a JSON body and print the response.
#
# Retries server errors (HTTP 5xx) and connection failures. Right after it
# starts, Karapace can answer reads but still fail a registration with
# "500 Internal Server Error", sometimes after the write went through.
# Retrying is safe: re-registering an existing schema returns its existing
# ID, and setting compatibility is idempotent. Client errors (HTTP 4xx), such
# as an incompatible schema, fail immediately.
MAX_ATTEMPTS=${MAX_ATTEMPTS:-10}
RETRY_DELAY=${RETRY_DELAY:-3}

call() {
  local method=$1 path=$2 body=$3 response status attempt
  for attempt in $(seq 1 "$MAX_ATTEMPTS"); do
    if response=$(curl -sS -w $'\n%{http_code}' -X "$method" "${SR_URL}${path}" -H "$CT" -d "$body" 2>&1); then
      status=${response##*$'\n'}
      response=${response%$'\n'*}
    else
      status=000
    fi
    if [ "$status" -ge 200 ] && [ "$status" -lt 300 ]; then
      echo "  $response"
      return 0
    fi
    if [ "$status" -ge 400 ] && [ "$status" -lt 500 ]; then
      echo "  $response" >&2
      echo "Request failed: $method $path returned HTTP $status" >&2
      exit 1
    fi
    echo "  attempt $attempt/$MAX_ATTEMPTS: HTTP $status: $response" >&2
    if [ "$attempt" -lt "$MAX_ATTEMPTS" ]; then
      sleep "$RETRY_DELAY"
    fi
  done
  echo "Request failed: $method $path still failing after $MAX_ATTEMPTS attempts" >&2
  exit 1
}

register() {
  local subject=$1 filter=$2 file=$3
  echo "Registering ${subject} from ${file}..."
  call POST "/subjects/${subject}/versions" "$(jq -n --rawfile s "$file" "$filter")"
}

register orders-value '{schema: $s}' schemas/orders-value.v1.avsc
register customers-value '{schema: $s}' schemas/customers-value.avsc
register shipping-value '{schema: $s}' schemas/shipping-value.avsc
register warehouse-events-value '{schemaType: "JSON", schema: $s}' schemas/warehouse-events-value.json
register inventory-location '{schemaType: "PROTOBUF", schema: $s}' schemas/inventory-location.proto
register inventory-events-value \
  '{schemaType: "PROTOBUF", schema: $s, references: [{name: "inventory-location.proto", subject: "inventory-location", version: 1}]}' \
  schemas/inventory-events-value.proto

echo "Setting BACKWARD compatibility on orders-value..."
call PUT /config/orders-value '{"compatibility": "BACKWARD"}'
echo "Setting FULL_TRANSITIVE compatibility on shipping-value..."
call PUT /config/shipping-value '{"compatibility": "FULL_TRANSITIVE"}'

# After BACKWARD is set, so Karapace checks v2 against it.
register orders-value '{schema: $s}' schemas/orders-value.v2.avsc

echo
echo "Subjects in ${SR_URL}:"
echo "  $(curl -sS "${SR_URL}/subjects")"

#!/bin/bash
# Seed kafka-source with the state a migration has to carry:
#   1. the SCRAM-SHA-256 user that karapace, console, the sample apps, and the
#      shadow link authenticate as
#   2. the application topics: orders, customers, shipping (3 partitions each)
#   3. ACLs for a few application principals
#
# Runs as the one-shot `kafka-init` service on every `docker compose up`,
# with `network_mode: "service:kafka-source"`, so 127.0.0.1:9095 reaches
# kafka-source's loopback-only plaintext BROKER listener (as a super user).
# Every step is idempotent, so rerunning it changes nothing.
set -euo pipefail

: "${SCRAM_USERNAME:?SCRAM_USERNAME not set -- check secrets/lab-credentials.env}"
: "${SCRAM_PASSWORD:?SCRAM_PASSWORD not set -- check secrets/lab-credentials.env}"

BOOTSTRAP="127.0.0.1:9095"
KAFKA_BIN=/opt/kafka/bin

echo "== SCRAM user =="
echo "Provisioning SCRAM-SHA-256 credentials for '${SCRAM_USERNAME}'..."
"$KAFKA_BIN/kafka-configs.sh" --bootstrap-server "$BOOTSTRAP" \
  --alter --add-config "SCRAM-SHA-256=[password=${SCRAM_PASSWORD}]" \
  --entity-type users --entity-name "${SCRAM_USERNAME}"

echo
echo "== Topics =="
for topic in orders customers shipping; do
  echo "Creating topic '${topic}' (3 partitions)..."
  "$KAFKA_BIN/kafka-topics.sh" --bootstrap-server "$BOOTSTRAP" \
    --create --if-not-exists \
    --topic "$topic" --partitions 3 --replication-factor 1
done

echo
echo "== ACLs =="
# The principals don't need to exist as users for their ACLs to be created.
# A mix of literal and prefixed patterns, and of ALLOW and DENY, so every
# variant shows up on the shadow cluster. These don't restrict the lab's own
# clients: they authenticate as ${SCRAM_USERNAME}, a super user.
acl() {
  "$KAFKA_BIN/kafka-acls.sh" --bootstrap-server "$BOOTSTRAP" --add "$@" >/dev/null
}
acl --allow-principal User:orders-app --operation Read --operation Describe --topic orders
acl --allow-principal User:orders-app --operation Read --group orders-app
acl --allow-principal User:customers-app --operation Write --operation Describe --topic customers
acl --allow-principal User:ops --operation Describe --topic ship --resource-pattern-type prefixed
acl --deny-principal User:orders-app --operation Delete --topic shipping
"$KAFKA_BIN/kafka-acls.sh" --bootstrap-server "$BOOTSTRAP" --list

echo
echo "Done."

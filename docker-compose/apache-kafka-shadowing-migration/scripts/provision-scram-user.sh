#!/bin/bash
# Provision the SCRAM-SHA-256 user that karapace, console, the sample apps, and the
# shadow link authenticate as on kafka-source.
#
# Runs as the one-shot `kafka-init` service with
# `network_mode: "service:kafka-source"`, so 127.0.0.1:9095 reaches
# kafka-source's loopback-only plaintext BROKER listener. KRaft stores SCRAM
# credentials in the metadata log, so this works against a live broker with
# no restart.
set -euo pipefail

: "${SCRAM_USERNAME:?SCRAM_USERNAME not set -- check secrets/lab-credentials.env}"
: "${SCRAM_PASSWORD:?SCRAM_PASSWORD not set -- check secrets/lab-credentials.env}"

BOOTSTRAP="127.0.0.1:9095"
KAFKA_BIN=/opt/kafka/bin

echo "Provisioning SCRAM-SHA-256 credentials for user '${SCRAM_USERNAME}' on kafka-source..."
"$KAFKA_BIN/kafka-configs.sh" --bootstrap-server "$BOOTSTRAP" \
  --alter --add-config "SCRAM-SHA-256=[password=${SCRAM_PASSWORD}]" \
  --entity-type users --entity-name "${SCRAM_USERNAME}"

echo
echo "Verifying:"
"$KAFKA_BIN/kafka-configs.sh" --bootstrap-server "$BOOTSTRAP" \
  --describe --entity-type users --entity-name "${SCRAM_USERNAME}"

echo
echo "Done."

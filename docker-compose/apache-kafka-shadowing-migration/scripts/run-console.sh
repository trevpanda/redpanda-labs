#!/bin/sh
# Start Redpanda Console with config/console.yaml, taking the SASL
# credentials from secrets/lab-credentials.env (loaded via env_file).
# Console maps KAFKA_SASL_USERNAME / KAFKA_SASL_PASSWORD onto
# kafka.sasl.username / kafka.sasl.password.
set -eu

: "${SCRAM_USERNAME:?SCRAM_USERNAME not set -- check secrets/lab-credentials.env}"
: "${SCRAM_PASSWORD:?SCRAM_PASSWORD not set -- check secrets/lab-credentials.env}"

export KAFKA_SASL_USERNAME="$SCRAM_USERNAME"
export KAFKA_SASL_PASSWORD="$SCRAM_PASSWORD"
export CONFIG_FILEPATH=/config/console.yaml

exec /app/console

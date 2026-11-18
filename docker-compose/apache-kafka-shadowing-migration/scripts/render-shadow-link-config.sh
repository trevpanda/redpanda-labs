#!/bin/sh
# Render config/shadow-link.yaml from shadow-link.yaml.tpl, filling in
# SCRAM_USERNAME/SCRAM_PASSWORD from secrets/scram-credentials.env. Runs as
# the one-shot `shadow-link-config-init` service, before redpanda-shadow
# starts.
set -eu

: "${SCRAM_USERNAME:?SCRAM_USERNAME not set -- check secrets/scram-credentials.env}"
: "${SCRAM_PASSWORD:?SCRAM_PASSWORD not set -- check secrets/scram-credentials.env}"

sed -e "s|\${SCRAM_USERNAME}|$SCRAM_USERNAME|g" \
    -e "s|\${SCRAM_PASSWORD}|$SCRAM_PASSWORD|g" \
    /config/shadow-link.yaml.tpl > /config/shadow-link.yaml

echo "Rendered /config/shadow-link.yaml from shadow-link.yaml.tpl"

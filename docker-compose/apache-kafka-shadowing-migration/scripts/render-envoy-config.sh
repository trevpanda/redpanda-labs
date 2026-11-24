#!/bin/sh
# Render config/envoy.yaml from config/envoy.yaml.tpl for registry-proxy.
#
# Envoy's basic auth filter takes htpasswd-style SHA hashes
# ({SHA}<base64 of the SHA-1 digest>), not plain passwords, and the Envoy
# image has no tools to compute one. So this one-shot service hashes
# SR_BASIC_PASSWORD from secrets/lab-credentials.env before Envoy starts.
set -eu

: "${SR_BASIC_USERNAME:?SR_BASIC_USERNAME not set -- check secrets/lab-credentials.env}"
: "${SR_BASIC_PASSWORD:?SR_BASIC_PASSWORD not set -- check secrets/lab-credentials.env}"

apk add --no-cache openssl >/dev/null 2>&1

SR_BASIC_SHA=$(printf '%s' "$SR_BASIC_PASSWORD" | openssl dgst -sha1 -binary | openssl base64 -A)

sed -e "s|\${SR_BASIC_USERNAME}|$SR_BASIC_USERNAME|g" \
    -e "s|\${SR_BASIC_SHA}|$SR_BASIC_SHA|g" \
    /config/envoy.yaml.tpl > /config/envoy.yaml
# Envoy runs as a non-root user.
chmod 644 /config/envoy.yaml

echo "Rendered /config/envoy.yaml"

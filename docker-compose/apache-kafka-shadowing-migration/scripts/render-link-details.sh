#!/bin/sh
# Write the values the Redpanda Cloud shadow link wizard asks for to
# config/link-details.txt, and render config/shadow-link.yaml (the same
# settings as YAML, for an rpk fallback). Runs as the one-shot
# link-details-init service on every `docker compose up`.
set -eu

: "${BORE_KAFKA_PORT:?}" "${BORE_REGISTRY_PORT:?}"
BORE_SERVER=${BORE_SERVER:-bore.pub}
KAFKA_PUBLIC_HOST=$BORE_SERVER
KAFKA_PUBLIC_PORT=$BORE_KAFKA_PORT
KARAPACE_PUBLIC_URL=http://$BORE_SERVER:$BORE_REGISTRY_PORT
: "${SCRAM_USERNAME:?}" "${SCRAM_PASSWORD:?}" "${SR_BASIC_USERNAME:?}" "${SR_BASIC_PASSWORD:?}"

sed -e "s|\${KAFKA_PUBLIC_HOST}|$KAFKA_PUBLIC_HOST|g" \
    -e "s|\${KAFKA_PUBLIC_PORT}|$KAFKA_PUBLIC_PORT|g" \
    -e "s|\${KARAPACE_PUBLIC_URL}|$KARAPACE_PUBLIC_URL|g" \
    -e "s|\${SCRAM_USERNAME}|$SCRAM_USERNAME|g" \
    -e "s|\${SCRAM_PASSWORD}|$SCRAM_PASSWORD|g" \
    -e "s|\${SR_BASIC_USERNAME}|$SR_BASIC_USERNAME|g" \
    -e "s|\${SR_BASIC_PASSWORD}|$SR_BASIC_PASSWORD|g" \
    /config/shadow-link.yaml.tpl > /config/shadow-link.yaml

cat > /config/link-details.txt <<DETAILS
Shadow link settings for the Redpanda Cloud wizard
==================================================
Regenerated on every \`docker compose up\` from the ports in .env. The
addresses stay the same until you pick new ports.

CONNECTION
  Source type ............ Bootstrap URL
  Bootstrap URL .......... $KAFKA_PUBLIC_HOST:$KAFKA_PUBLIC_PORT
  TLS .................... Enabled, with a custom CA certificate (below)
  Authentication ......... SCRAM, mechanism SCRAM-SHA-256
  Username ............... $SCRAM_USERNAME
  Password ............... $SCRAM_PASSWORD
                           (store it as a Cloud secret, for example
                           KAFKA_SOURCE_PASSWORD, and enter the secret ID)

CONFIGURATION
  Topics ................. Include, literal: orders, customers, shipping
  Starting offset ........ Earliest
  Consumer groups ........ Include, literal: orders-app
  ACLs ................... Principals User:orders-app, User:customers-app, User:ops

SCHEMA REGISTRY (API mode)
  Source URL ............. $KARAPACE_PUBLIC_URL
  Username ............... $SR_BASIC_USERNAME
  Password ............... $SR_BASIC_PASSWORD
                           (store it as a Cloud secret, for example
                           KARAPACE_PASSWORD, if the wizard asks for a secret ID)
  Subjects ............... All, default context (".")

CUSTOM CA CERTIFICATE (paste all of it, including the BEGIN/END lines)
$(cat /certs/ca.crt)
DETAILS
chmod 644 /config/link-details.txt /config/shadow-link.yaml

echo "Wrote config/link-details.txt and config/shadow-link.yaml"

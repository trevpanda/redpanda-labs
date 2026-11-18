#!/bin/sh
# Generate a throwaway CA and a broker certificate for kafka-source's
# SASL_SSL listeners. Runs as the one-shot `cert-init` service.
#
# Idempotent: if certs already exist from a previous `docker compose up`,
# they're left alone so every client keeps trusting the same CA.
#
#   ca.crt               - shared trust anchor (PEM). karapace, redpanda-shadow
#                          and python-client verify kafka-source against it.
#   broker-keystore.p12  - kafka-source's cert + key (PKCS12), referenced by
#                          KAFKA_SSL_KEYSTORE_LOCATION in docker-compose.yml.
#   broker_jaas.conf     - enables the SCRAM login module (no credentials in
#                          it; SCRAM users live in the KRaft metadata log).
set -eu

CERT_DIR=/certs
# Demo-only. Must match KAFKA_SSL_KEYSTORE_PASSWORD / KAFKA_SSL_KEY_PASSWORD
# in docker-compose.yml.
KEYSTORE_PASSWORD=broker-keystore-demo-password

if [ -f "$CERT_DIR/ca.crt" ] && [ -f "$CERT_DIR/broker-keystore.p12" ] && [ -f "$CERT_DIR/broker_jaas.conf" ]; then
  echo "Certs already exist in $CERT_DIR, skipping generation."
  exit 0
fi

apk add --no-cache openssl >/dev/null 2>&1

echo "Generating demo CA..."
openssl req -x509 -newkey rsa:2048 -days 3650 -nodes \
  -keyout "$CERT_DIR/ca.key" -out "$CERT_DIR/ca.crt" \
  -subj "/CN=redpanda-labs-demo-ca"

echo "Generating kafka-source broker cert..."
openssl req -newkey rsa:2048 -nodes \
  -keyout "$CERT_DIR/broker.key" -out "$CERT_DIR/broker.csr" \
  -subj "/CN=kafka-source"

# kafka-source: other containers. localhost/127.0.0.1: clients on your host.
printf 'subjectAltName=DNS:kafka-source,DNS:localhost,IP:127.0.0.1\n' > "$CERT_DIR/broker.ext"

openssl x509 -req -in "$CERT_DIR/broker.csr" \
  -CA "$CERT_DIR/ca.crt" -CAkey "$CERT_DIR/ca.key" -CAcreateserial \
  -days 3650 -out "$CERT_DIR/broker.crt" \
  -extfile "$CERT_DIR/broker.ext"

echo "Packaging broker cert + key into a PKCS12 keystore..."
openssl pkcs12 -export \
  -in "$CERT_DIR/broker.crt" -inkey "$CERT_DIR/broker.key" \
  -certfile "$CERT_DIR/ca.crt" -name kafka-source \
  -out "$CERT_DIR/broker-keystore.p12" \
  -passout "pass:$KEYSTORE_PASSWORD"

cat > "$CERT_DIR/broker_jaas.conf" <<'EOF'
KafkaServer {
  org.apache.kafka.common.security.scram.ScramLoginModule required;
};
EOF

rm -f "$CERT_DIR/broker.csr" "$CERT_DIR/broker.ext" "$CERT_DIR/ca.srl"
# The apache/kafka image runs as a non-root user, so the keystore and JAAS
# file must be world-readable. Private keys stay owner-only.
chmod 644 "$CERT_DIR/ca.crt" "$CERT_DIR/broker.crt" "$CERT_DIR/broker-keystore.p12" "$CERT_DIR/broker_jaas.conf"
chmod 600 "$CERT_DIR/ca.key" "$CERT_DIR/broker.key"

echo "Done. Wrote ca.crt, broker.crt/.key, broker-keystore.p12, broker_jaas.conf to $CERT_DIR"

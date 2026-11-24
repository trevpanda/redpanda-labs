#!/bin/sh
# Demo CA + broker certificate for kafka-source's SASL_SSL listeners.
# Runs as the one-shot cert-init service.
#
# Idempotent: generated once and reused, so the CA you paste into the
# Redpanda Cloud shadow link stays valid across restarts.
#
#   ca.crt               - trust anchor. Redpanda Cloud, Console, Karapace,
#                          and the sample apps verify kafka-source against it.
#   broker-keystore.p12  - kafka-source's cert + key. Its SAN includes
#                          bore.pub, the hostname Redpanda Cloud connects to.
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

# kafka-source: containers on the lab network. bore.pub: Redpanda Cloud.
printf 'subjectAltName=DNS:kafka-source,DNS:bore.pub,DNS:localhost,IP:127.0.0.1\n' > "$CERT_DIR/broker.ext"

openssl x509 -req -in "$CERT_DIR/broker.csr" \
  -CA "$CERT_DIR/ca.crt" -CAkey "$CERT_DIR/ca.key" -CAcreateserial \
  -days 825 -out "$CERT_DIR/broker.crt" \
  -extfile "$CERT_DIR/broker.ext"

openssl pkcs12 -export \
  -in "$CERT_DIR/broker.crt" -inkey "$CERT_DIR/broker.key" \
  -certfile "$CERT_DIR/ca.crt" -name kafka-source \
  -out "$CERT_DIR/broker-keystore.p12" \
  -passout "pass:$KEYSTORE_PASSWORD"

cat > "$CERT_DIR/broker_jaas.conf" <<'JAAS'
KafkaServer {
  org.apache.kafka.common.security.scram.ScramLoginModule required;
};
JAAS

rm -f "$CERT_DIR/broker.csr" "$CERT_DIR/broker.ext" "$CERT_DIR/ca.srl"
# apache/kafka and Console run as non-root users, so these must be readable.
chmod 644 "$CERT_DIR/ca.crt" "$CERT_DIR/broker.crt" "$CERT_DIR/broker-keystore.p12" "$CERT_DIR/broker_jaas.conf"
chmod 600 "$CERT_DIR/ca.key" "$CERT_DIR/broker.key"

echo "Done."

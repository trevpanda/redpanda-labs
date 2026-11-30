#!/bin/sh
# Demo CA + broker certificate for kafka-source's SASL_SSL listeners.
# Runs as the one-shot cert-init service on every `docker compose up`.
#
#   ca.crt / ca.key      - created once and then reused, so the CA you paste
#                          into the Redpanda Cloud shadow link stays valid.
#   broker-keystore.p12  - kafka-source's cert + key. Its SAN must include
#                          $BORE_SERVER, the address Redpanda Cloud connects
#                          to, so it's reissued (with the same CA) whenever
#                          BORE_SERVER changes.
#   broker_jaas.conf     - enables the SCRAM login module (no credentials in
#                          it; SCRAM users live in the KRaft metadata log).
set -eu

CERT_DIR=/certs
BORE_SERVER=${BORE_SERVER:-bore.pub}
# Demo-only. Must match KAFKA_SSL_KEYSTORE_PASSWORD / KAFKA_SSL_KEY_PASSWORD
# in docker-compose.yml.
KEYSTORE_PASSWORD=broker-keystore-demo-password

# An IPv4 address goes in the SAN as IP:, anything else as DNS:.
if echo "$BORE_SERVER" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'; then
  SERVER_SAN="IP:$BORE_SERVER"
else
  SERVER_SAN="DNS:$BORE_SERVER"
fi

apk add --no-cache openssl >/dev/null 2>&1

if [ -f "$CERT_DIR/broker.crt" ] && [ -f "$CERT_DIR/broker-keystore.p12" ] && [ -f "$CERT_DIR/broker_jaas.conf" ] \
   && openssl x509 -in "$CERT_DIR/broker.crt" -noout -ext subjectAltName 2>/dev/null \
      | tr ',' '\n' | sed 's/^ *//; s/IP Address:/IP:/' | grep -qx "$SERVER_SAN"; then
  echo "Broker cert already covers $BORE_SERVER, skipping generation."
  exit 0
fi

if [ -f "$CERT_DIR/ca.crt" ] && [ -f "$CERT_DIR/ca.key" ]; then
  echo "Reusing existing demo CA in $CERT_DIR."
else
  echo "Generating demo CA..."
  openssl req -x509 -newkey rsa:2048 -days 3650 -nodes \
    -keyout "$CERT_DIR/ca.key" -out "$CERT_DIR/ca.crt" \
    -subj "/CN=redpanda-labs-demo-ca"
fi

echo "Issuing kafka-source broker cert for: kafka-source, localhost, $BORE_SERVER"
openssl req -newkey rsa:2048 -nodes \
  -keyout "$CERT_DIR/broker.key" -out "$CERT_DIR/broker.csr" \
  -subj "/CN=kafka-source"

# kafka-source: containers on the lab network. $BORE_SERVER: Redpanda Cloud.
printf 'subjectAltName=DNS:kafka-source,DNS:localhost,IP:127.0.0.1,%s\n' "$SERVER_SAN" > "$CERT_DIR/broker.ext"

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

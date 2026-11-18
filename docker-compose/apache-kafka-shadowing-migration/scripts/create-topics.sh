#!/bin/bash
# Create the application topics on kafka-source, the way they'd already
# exist on a cluster you're migrating away from. Multiple partitions make
# it visible that the shadow topics keep the source's partition layout.
#
# Runs kafka-topics.sh inside kafka-source via `docker exec`, against the
# loopback-only plaintext BROKER listener.
set -euo pipefail

BROKER="127.0.0.1:9095"

for topic in orders customers shipping; do
  echo "Creating topic '${topic}' (3 partitions)..."
  docker exec kafka-source /opt/kafka/bin/kafka-topics.sh \
    --bootstrap-server "$BROKER" \
    --create --if-not-exists \
    --topic "$topic" --partitions 3 --replication-factor 1
done

echo
echo "Topics on kafka-source:"
docker exec kafka-source /opt/kafka/bin/kafka-topics.sh --bootstrap-server "$BROKER" --list
